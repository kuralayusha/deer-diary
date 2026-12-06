-- Supabase Storage bucket + policies for diary photos.
-- Bucket is private; app reads/writes via signed URLs.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'diary-media',
  'diary-media',
  false,
  10485760,
  array['image/jpeg', 'image/jpg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "diary_media_insert_own_member_path" on storage.objects;
drop policy if exists "diary_media_select_own_member_path" on storage.objects;
drop policy if exists "diary_media_update_own_member_path" on storage.objects;
drop policy if exists "diary_media_delete_own_member_path" on storage.objects;

create policy "diary_media_insert_own_member_path"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'diary-media'
    and split_part(name, '/', 1) = 'pairs'
    and split_part(name, '/', 3) = 'users'
    and split_part(name, '/', 4) = (select auth.uid())::text
    and exists (
      select 1
      from public.pairs p
      where p.id::text = split_part(name, '/', 2)
      and (p.user_a_id = (select auth.uid()) or p.user_b_id = (select auth.uid()))
    )
  );

-- Partner photos are only reachable through the API, which applies the reveal rule.
create policy "diary_media_select_own_member_path"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'diary-media'
    and split_part(name, '/', 4) = (select auth.uid())::text
  );

create policy "diary_media_update_own_member_path"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'diary-media'
    and split_part(name, '/', 4) = (select auth.uid())::text
  )
  with check (
    bucket_id = 'diary-media'
    and split_part(name, '/', 1) = 'pairs'
    and split_part(name, '/', 3) = 'users'
    and split_part(name, '/', 4) = (select auth.uid())::text
    and exists (
      select 1
      from public.pairs p
      where p.id::text = split_part(name, '/', 2)
      and (p.user_a_id = (select auth.uid()) or p.user_b_id = (select auth.uid()))
    )
  );

create policy "diary_media_delete_own_member_path"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'diary-media'
    and split_part(name, '/', 4) = (select auth.uid())::text
  );
