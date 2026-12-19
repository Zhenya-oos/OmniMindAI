-- OmniMind AI 3.1.0: run the ENTIRE file in Supabase SQL Editor.
-- Idempotent. Retains the old snapshot table for migration and backup.
begin;
create table if not exists public.omni_cloud_state (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  revision bigint not null check (revision > 0),
  payload jsonb not null check (jsonb_typeof(payload) = 'object'),
  updated_at timestamptz not null default now()
);
alter table public.omni_cloud_state enable row level security;
revoke all on public.omni_cloud_state from public, anon, authenticated;
grant select on public.omni_cloud_state to authenticated;
drop policy if exists omni_read_own on public.omni_cloud_state;
create policy omni_read_own on public.omni_cloud_state for select to authenticated using ((select auth.uid()) = owner_id);
drop policy if exists omni_insert_own on public.omni_cloud_state;
drop policy if exists omni_update_own on public.omni_cloud_state;
-- Freeze legacy writers so a migrated snapshot cannot silently diverge.
do $$ begin
  if to_regprocedure('public.omni_compare_and_swap(bigint,jsonb)') is not null then
    execute 'revoke all on function public.omni_compare_and_swap(bigint,jsonb) from public, anon, authenticated';
  end if;
end $$;

create table if not exists public.omni_cloud_records (
  owner_id uuid not null references auth.users(id) on delete cascade,
  record_key text not null check (record_key ~ '^(chat:[0-9a-f-]{36}|message:[0-9a-f-]{36}:[0-9a-f-]{36}|preferences|migration)$'),
  revision bigint not null check (revision > 0),
  hash text not null check (hash ~ '^[0-9a-f]{64}$'),
  payload jsonb not null check (jsonb_typeof(payload) = 'object'),
  updated_at timestamptz not null default now(),
  primary key (owner_id, record_key),
  unique (owner_id, revision)
);
alter table public.omni_cloud_records enable row level security;
revoke all on public.omni_cloud_records from public, anon, authenticated;
grant select on public.omni_cloud_records to authenticated;
drop policy if exists omni_records_read on public.omni_cloud_records;
create policy omni_records_read on public.omni_cloud_records for select to authenticated using ((select auth.uid()) = owner_id);

-- All writes run under an owner-scoped transaction lock. Revisions increase in commit
-- order for that owner, including across devices; no sequence gaps can hide a late commit.
-- A batch is either completely accepted or rejected before any row changes.
create or replace function public.omni_write_records(changes jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  item jsonb;
  k text;
  h text;
  p jsonb;
  expected bigint;
  existing bigint;
  existing_payload jsonb;
  last_revision bigint;
  parent_key text;
  parent_payload jsonb;
begin
  if uid is null then raise exception 'authentication required'; end if;
  if jsonb_typeof(changes) is distinct from 'array' then raise exception 'invalid batch'; end if;
  if jsonb_array_length(changes) not between 1 and 30 then raise exception 'invalid batch size'; end if;
  if (select count(distinct value->>'record_key') from jsonb_array_elements(changes)) <> jsonb_array_length(changes) then
    raise exception 'duplicate or missing record key';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text, 0));
  for item in select value from jsonb_array_elements(changes) loop
    k := item->>'record_key'; h := item->>'hash'; p := item->'payload'; expected := (item->>'expected_revision')::bigint;
    if k is null or k !~ '^(chat:[0-9a-f-]{36}|message:[0-9a-f-]{36}:[0-9a-f-]{36}|preferences|migration)$'
       or h is null or h !~ '^[0-9a-f]{64}$' or expected is null or expected < 0
       or jsonb_typeof(p) is distinct from 'object' then raise exception 'invalid record'; end if;
    if k like 'chat:%' then
      if p ? 'deletedAt' then
        if lower(coalesce(p->>'chatID','')) <> split_part(k, ':', 2) or jsonb_typeof(p->'deletedAt') is distinct from 'number' then raise exception 'invalid chat tombstone'; end if;
      elsif lower(coalesce(p->'chat'->>'id','')) <> split_part(k, ':', 2) or p->'chat'->'messages' is distinct from '[]'::jsonb then
        raise exception 'invalid chat header';
      end if;
    elsif k like 'message:%' then
      if lower(coalesce(p->>'chatID','')) <> split_part(k, ':', 2) or lower(coalesce(p->'message'->>'id','')) <> split_part(k, ':', 3) then raise exception 'invalid message'; end if;
      parent_key := 'chat:' || split_part(k, ':', 2);
      select payload into parent_payload from public.omni_cloud_records where owner_id = uid and record_key = parent_key;
      if parent_payload ? 'deletedAt' then return false; end if;
      if exists (select 1 from jsonb_array_elements(changes) c where c->>'record_key' = parent_key and c->'payload' ? 'deletedAt') then return false; end if;
    elsif k = 'preferences' and jsonb_typeof(p->'preferences') is distinct from 'object' then raise exception 'invalid preferences';
    elsif k = 'migration' and p->'migrated' is distinct from 'true'::jsonb then raise exception 'invalid migration marker';
    end if;
    select revision, payload into existing, existing_payload from public.omni_cloud_records where owner_id = uid and record_key = k;
    if coalesce(existing, 0) <> expected then return false; end if;
    if k like 'chat:%' and existing_payload ? 'deletedAt' and not (p ? 'deletedAt') then return false; end if;
  end loop;
  select coalesce(max(revision), 0) into last_revision from public.omni_cloud_records where owner_id = uid;
  for item in select value from jsonb_array_elements(changes) loop
    k := item->>'record_key'; h := item->>'hash'; p := item->'payload';
    last_revision := last_revision + 1;
    insert into public.omni_cloud_records(owner_id, record_key, revision, hash, payload, updated_at)
      values(uid, k, last_revision, h, p, now())
      on conflict (owner_id, record_key) do update set revision = excluded.revision, hash = excluded.hash, payload = excluded.payload, updated_at = excluded.updated_at;
    if k like 'chat:%' and p ? 'deletedAt' then
      -- Keep the tombstone for offline devices; remove its old message rows.
      delete from public.omni_cloud_records where owner_id = uid and record_key like 'message:' || split_part(k, ':', 2) || ':%';
    end if;
  end loop;
  return true;
end; $$;
revoke all on function public.omni_write_records(jsonb) from public, anon, authenticated;
grant execute on function public.omni_write_records(jsonb) to authenticated;

-- Private, immutable, content-addressed objects. The API only uses the signed-in JWT.
-- No aggregate per-account limit here; project quotas and per-object limits still apply.
insert into storage.buckets(id, name, public) values ('omni-private-files', 'omni-private-files', false)
on conflict (id) do update set public = false;
drop policy if exists omni_files_read on storage.objects;
create policy omni_files_read on storage.objects for select to authenticated using (
  bucket_id = 'omni-private-files' and (storage.foldername(name))[1] = (select auth.uid())::text
);
drop policy if exists omni_files_insert on storage.objects;
create policy omni_files_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'omni-private-files' and (storage.foldername(name))[1] = (select auth.uid())::text
  and name ~ '^[0-9a-f-]{36}/[0-9a-f]{64}$'
);
-- Intentionally no UPDATE or DELETE permission: objects are immutable and may be
-- shared by multiple messages of one user. Orphan cleanup requires a separate trusted job.
commit;
