-- Isolated visual-only editorial configuration. No access/patch tables are used.
create table public.itunes_visual_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.itunes_visual_admins enable row level security;
revoke all on public.itunes_visual_admins from anon, authenticated;
grant select on public.itunes_visual_admins to authenticated;
create policy "Read own visual admin membership" on public.itunes_visual_admins
  for select to authenticated using (user_id = (select auth.uid()));

create table public.itunes_visual_revisions (
  id uuid primary key default gen_random_uuid(),
  slot text not null check (slot in ('home','holograms','login')),
  image_path text check (image_path is null or image_path ~ '^(home|holograms|login)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp)$'),
  created_at timestamptz not null default now(),
  constraint visual_path_matches_slot check (image_path is null or split_part(image_path,'/',1)=slot)
);
create index itunes_visual_latest_idx on public.itunes_visual_revisions(slot,created_at desc,id desc);
alter table public.itunes_visual_revisions enable row level security;
revoke all on public.itunes_visual_revisions from anon, authenticated;
grant select on public.itunes_visual_revisions to anon,authenticated;
grant insert(slot,image_path) on public.itunes_visual_revisions to authenticated;
create policy "Public visual configuration read" on public.itunes_visual_revisions for select to anon,authenticated using (true);
create policy "Visual admins publish revisions" on public.itunes_visual_revisions
 for insert to authenticated with check (exists (select 1 from public.itunes_visual_admins where user_id=(select auth.uid())));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values ('itunes-editorial-images','itunes-editorial-images',true,12000000,array['image/jpeg','image/png','image/webp']);
create policy "Visual admins upload immutable images" on storage.objects
 for insert to authenticated with check (
 bucket_id='itunes-editorial-images' and
 name ~ '^(home|holograms|login)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp)$' and
 exists (select 1 from public.itunes_visual_admins where user_id=(select auth.uid()))
 );

-- Independent public application status. Only visual administrators can edit it.
create table public.itunes_maintenance_status (
  id smallint primary key default 1 check (id = 1),
  enabled boolean not null default true,
  message text not null default 'La aplicación está en mantenimiento. Volveremos pronto.' check (char_length(btrim(message)) between 1 and 500)
);
alter table public.itunes_maintenance_status enable row level security;
revoke all on public.itunes_maintenance_status from public, anon, authenticated;
grant select on public.itunes_maintenance_status to anon, authenticated;
grant update(enabled, message) on public.itunes_maintenance_status to authenticated;
create policy "Public app status read" on public.itunes_maintenance_status
  for select to anon, authenticated using (id = 1);
create policy "Visual admins update app status" on public.itunes_maintenance_status
  for update to authenticated
  using (id = 1 and exists (select 1 from public.itunes_visual_admins where user_id = (select auth.uid())))
  with check (id = 1 and exists (select 1 from public.itunes_visual_admins where user_id = (select auth.uid())));
insert into public.itunes_maintenance_status (id) values (1);
