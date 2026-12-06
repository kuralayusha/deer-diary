-- RLS policies for pair-scoped diary domain tables.
-- Fixes "new row violates row-level security policy for table diary_entries".
-- Run in Supabase SQL Editor.

alter table public.pairs enable row level security;
alter table public.diary_entries enable row level security;
alter table public.diary_settings enable row level security;
alter table public.pair_milestones enable row level security;

-- pairs: only pair members can read their own pair rows
drop policy if exists "pairs_select_member" on public.pairs;
create policy "pairs_select_member"
  on public.pairs for select
  using (
    (select auth.uid()) = user_a_id
    or (select auth.uid()) = user_b_id
  );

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

-- diary_entries: pair members can insert only their own author row
drop policy if exists "diary_entries_insert_member_own_author" on public.diary_entries;
create policy "diary_entries_insert_member_own_author"
  on public.diary_entries for insert
  with check (
    author_user_id = (select auth.uid())
    and exists (
      select 1
      from public.pairs p
      where p.id = diary_entries.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  );

-- diary_entries: only author can update own row (still must be in pair)
drop policy if exists "diary_entries_update_author_only" on public.diary_entries;
create policy "diary_entries_update_author_only"
  on public.diary_entries for update
  using (
    author_user_id = (select auth.uid())
    and exists (
      select 1
      from public.pairs p
      where p.id = diary_entries.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  )
  with check (
    author_user_id = (select auth.uid())
    and exists (
      select 1
      from public.pairs p
      where p.id = diary_entries.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  );

-- diary_entries: only author can delete own row
drop policy if exists "diary_entries_delete_author_only" on public.diary_entries;
create policy "diary_entries_delete_author_only"
  on public.diary_entries for delete
  using (
    author_user_id = (select auth.uid())
    and exists (
      select 1
      from public.pairs p
      where p.id = diary_entries.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  );

-- diary_settings: pair members can read
drop policy if exists "diary_settings_select_member" on public.diary_settings;
create policy "diary_settings_select_member"
  on public.diary_settings for select
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = diary_settings.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  );

-- diary_settings: only inviter/owner can update
drop policy if exists "diary_settings_update_owner_only" on public.diary_settings;
create policy "diary_settings_update_owner_only"
  on public.diary_settings for update
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = diary_settings.pair_id
        and p.inviter_user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from public.pairs p
      where p.id = diary_settings.pair_id
        and p.inviter_user_id = (select auth.uid())
    )
  );

-- pair_milestones: pair members can read
drop policy if exists "pair_milestones_select_member" on public.pair_milestones;
create policy "pair_milestones_select_member"
  on public.pair_milestones for select
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = pair_milestones.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  );

-- pair_milestones: only owner can insert/update/delete
drop policy if exists "pair_milestones_insert_owner_only" on public.pair_milestones;
create policy "pair_milestones_insert_owner_only"
  on public.pair_milestones for insert
  with check (
    exists (
      select 1
      from public.pairs p
      where p.id = pair_milestones.pair_id
        and p.inviter_user_id = (select auth.uid())
    )
  );

drop policy if exists "pair_milestones_update_owner_only" on public.pair_milestones;
create policy "pair_milestones_update_owner_only"
  on public.pair_milestones for update
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = pair_milestones.pair_id
        and p.inviter_user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from public.pairs p
      where p.id = pair_milestones.pair_id
        and p.inviter_user_id = (select auth.uid())
    )
  );

drop policy if exists "pair_milestones_delete_owner_only" on public.pair_milestones;
create policy "pair_milestones_delete_owner_only"
  on public.pair_milestones for delete
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = pair_milestones.pair_id
        and p.inviter_user_id = (select auth.uid())
    )
  );
