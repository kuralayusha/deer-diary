-- Only for databases created before these fixes. Fresh installs do not need this file.

begin;

drop policy if exists "pair_invites_insert_own" on public.pair_invites;

-- Blind entry: you always see your own rows; your partner's row for a date
-- only after you have written yours. security definer avoids RLS recursion.
create or replace function public.has_own_diary_entry(p_pair_id uuid, p_entry_date date)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.diary_entries
    where pair_id = p_pair_id
      and entry_date = p_entry_date
      and author_user_id = auth.uid()
  );
$$;

drop policy if exists "diary_entries_select_member" on public.diary_entries;
create policy "diary_entries_select_member"
  on public.diary_entries for select
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = diary_entries.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
    and (
      author_user_id = (select auth.uid())
      or public.has_own_diary_entry(pair_id, entry_date)
    )
  );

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

commit;
