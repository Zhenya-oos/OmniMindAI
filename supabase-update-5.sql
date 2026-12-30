-- Optional. Install on the same Supabase project as authentication. No changes to v3/v4.
begin;
create table if not exists public.omni_memory_v5 (
  owner uuid primary key references auth.users on delete cascade,
  rev bigint not null default 0,
  book jsonb not null default '[]'::jsonb
);
create table if not exists public.omni_control_v5 (
  owner uuid primary key references auth.users on delete cascade,
  paused boolean not null default false,
  device text,
  stamp date,
  runs integer not null default 0
);
create table if not exists public.omni_watch_v5 (
  id uuid primary key,
  owner uuid not null references auth.users on delete cascade,
  topic text not null check(length(topic) between 2 and 300),
  due double precision not null,
  cadence integer not null check(cadence in (0,1,7)),
  state text not null default 'waiting' check(state in ('waiting','running','done','paused','error')),
  ticket uuid, lease timestamptz, report text, problem text, ran double precision
);
alter table public.omni_watch_v5 add column if not exists changed double precision;
create index if not exists omni_watch_owner on public.omni_watch_v5(owner,due);
alter table public.omni_memory_v5 enable row level security;
alter table public.omni_control_v5 enable row level security;
alter table public.omni_watch_v5 enable row level security;
-- All client access goes through the account-bound RPCs below.
revoke all on public.omni_memory_v5,public.omni_control_v5,public.omni_watch_v5 from public, anon, authenticated;

create or replace function public.omni_sync_v5(expected_rev bigint default null, items jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); m public.omni_memory_v5; wrote boolean := false;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  insert into public.omni_memory_v5(owner) values(uid) on conflict do nothing;
  select * into m from public.omni_memory_v5 where owner=uid for update;
  if expected_rev=m.rev and items is not null then
    if jsonb_typeof(items)<>'array' or octet_length(items::text)>2000000 then raise exception 'Invalid memory size'; end if;
    update public.omni_memory_v5 set book=items,rev=rev+1 where owner=uid returning * into m;
    wrote := true;
  end if;
  return jsonb_build_object('rev',m.rev,'items',m.book,'written',wrote);
end $$;

create or replace function public.omni_jobs_v5(op text default 'list', job uuid default null,
  subject text default null, run_at double precision default null, days integer default 0, token text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); t double precision := extract(epoch from now()); is_paused boolean;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  insert into public.omni_control_v5(owner) values(uid) on conflict do nothing;
  select paused into is_paused from public.omni_control_v5 where owner=uid for update;
  if op='create' then
    if job is null or run_at is null or run_at < t-300 or run_at > t+316224000 or
       (select count(*) from public.omni_watch_v5 where owner=uid)>=30 then raise exception 'Проверьте время и лимит 30 задач'; end if;
    insert into public.omni_watch_v5(id,owner,topic,due,cadence) values(job,uid,trim(subject),run_at,days);
  elsif op='delete' then
    delete from public.omni_watch_v5 where owner=uid and id=job;
  elsif op='pause' then
    update public.omni_watch_v5 set state='paused',ticket=null,lease=null where owner=uid and id=job and state in ('waiting','running');
  elsif op='resume' then
    update public.omni_watch_v5 set state='waiting',problem=null,due=greatest(due,t) where owner=uid and id=job and state in ('paused','error');
  elsif op in ('stop','start') then
    is_paused := op='stop';
    update public.omni_control_v5 set paused=is_paused where owner=uid;
    if is_paused then
      update public.omni_watch_v5 set state='waiting',ticket=null,lease=null where owner=uid and state='running';
    end if;
  elsif op='device' then
    if token is not null and token !~ '^[a-f0-9]{32,512}$' then raise exception 'Invalid APNs token'; end if;
    update public.omni_control_v5 set device=null where device=token and owner<>uid;
    update public.omni_control_v5 set device=token where owner=uid;
  elsif op is distinct from 'list' then raise exception 'Invalid operation';
  end if;
  return jsonb_build_object('paused',is_paused,'jobs',coalesce((
    select jsonb_agg(to_jsonb(w)-'owner'-'ticket'-'lease' order by w.due)
    from public.omni_watch_v5 w where w.owner=uid
  ),'[]'::jsonb));
end $$;

-- Only the worker may lease work. Daily search quota is per account and UTC day.
create or replace function public.omni_take_v5(owners uuid[], daily_cap integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare j public.omni_watch_v5; d date := (now() at time zone 'UTC')::date;
begin
  if daily_cap is null or daily_cap not between 1 and 1000 then raise exception 'Invalid quota'; end if;
  select w.* into j from public.omni_watch_v5 w join public.omni_control_v5 c on c.owner=w.owner
    where w.owner=any(owners) and not c.paused and w.due<=extract(epoch from now())
    and (w.state='waiting' or (w.state='running' and w.lease<now()))
    and (c.stamp is distinct from d or c.runs<daily_cap)
    order by w.due limit 1 for update of c,w skip locked;
  if not found then return null; end if;
  update public.omni_control_v5 set runs=case when stamp=d then runs+1 else 1 end, stamp=d where owner=j.owner;
  update public.omni_watch_v5 set state='running',ticket=gen_random_uuid(),lease=now()+interval '3 minutes'
    where id=j.id returning * into j;
  return jsonb_build_object('job',j.id,'claim',j.ticket,'topic',j.topic,'previous',case when j.problem is null then j.report else null end);
end $$;

create or replace function public.omni_finish_v5(job uuid, claim uuid, body text, failure text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare j public.omni_watch_v5; t double precision := extract(epoch from now()); notify_device text;
begin
  update public.omni_watch_v5 set
    state=case when failure is not null then 'error' when cadence=0 then 'done' else 'waiting' end,
    problem=left(failure,300), report=case when failure is null then left(body,12000) else report end,
    changed=case when failure is not null or problem is not null or report is distinct from left(body,12000) then t else coalesce(changed,ran,t) end,
    ran=t, lease=null,ticket=null,
    due=case when cadence=0 or failure is not null then due else
      due+(1+floor(greatest(0,t-due)/(cadence*86400)))*cadence*86400 end
    where id=job and state='running' and ticket=claim and lease>=now() returning * into j;
  if not found then return null; end if;
  select device into notify_device from public.omni_control_v5 where owner=j.owner and not paused;
  return jsonb_build_object('device',notify_device);
end $$;

revoke all on function public.omni_sync_v5(bigint,jsonb),public.omni_jobs_v5(text,uuid,text,double precision,integer,text),
  public.omni_take_v5(uuid[],integer),public.omni_finish_v5(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.omni_sync_v5(bigint,jsonb),public.omni_jobs_v5(text,uuid,text,double precision,integer,text) to authenticated;
grant execute on function public.omni_take_v5(uuid[],integer),public.omni_finish_v5(uuid,uuid,text,text) to service_role;
notify pgrst,'reload schema';
commit;
