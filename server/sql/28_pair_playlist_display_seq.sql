-- Human-readable Spotify playlist titles: "Gammy Diary · 001" (global increment, not the UUID).

create sequence if not exists public.pair_spotify_playlist_display_seq
  as integer
  start with 1
  increment by 1
  minvalue 1
  no maxvalue
  cache 1;

create or replace function public.next_pair_playlist_display_number()
returns integer
language sql
security definer
set search_path = public
as $$
  select nextval('public.pair_spotify_playlist_display_seq')::integer;
$$;

comment on function public.next_pair_playlist_display_number() is
  'Next display index for Gammy Diary Spotify playlist names (service_role only).';

revoke all on function public.next_pair_playlist_display_number() from public;
grant execute on function public.next_pair_playlist_display_number() to service_role;
