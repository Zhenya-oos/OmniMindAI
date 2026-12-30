-- Optional public UI metadata. No changes to chats, accounts, or storage.
create table if not exists public.omni_release_catalog (
    channel text primary key,
    configuration jsonb not null
);
alter table public.omni_release_catalog enable row level security;
revoke all on table public.omni_release_catalog from public, anon, authenticated;
grant select on table public.omni_release_catalog to anon, authenticated;
drop policy if exists omni_read_stable on public.omni_release_catalog;
create policy omni_read_stable on public.omni_release_catalog for select to anon, authenticated
using (channel = 'ios4');
insert into public.omni_release_catalog(channel,configuration)
values ('ios4','{"revision":1,"labels":{},"priceNotes":{},"showPriceNotes":false,"galleryPreviewSize":68}'::jsonb)
on conflict (channel) do nothing;
