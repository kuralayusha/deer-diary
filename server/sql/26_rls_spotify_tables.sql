-- spotify_admin: no client access (service_role bypasses RLS).
-- pair_spotify_playlists: pair members can read; writes via service_role only.

alter table public.spotify_admin enable row level security;
alter table public.pair_spotify_playlists enable row level security;

-- spotify_admin: intentionally no policies for authenticated users.

-- pair_spotify_playlists: members of the pair can read the mapping
drop policy if exists "pair_spotify_playlists_select_member" on public.pair_spotify_playlists;
create policy "pair_spotify_playlists_select_member"
  on public.pair_spotify_playlists for select
  using (
    exists (
      select 1
      from public.pairs p
      where p.id = pair_spotify_playlists.pair_id
        and ((select auth.uid()) = p.user_a_id or (select auth.uid()) = p.user_b_id)
    )
  );
