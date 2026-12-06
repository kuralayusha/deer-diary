-- Only for databases created before the Spotify integration was removed.
-- Fresh installs do not need this file.
-- WARNING: this permanently deletes stored songs, playlist links and Spotify tokens.

begin;

drop table if exists public.pair_spotify_playlists;
drop table if exists public.spotify_admin;

alter table public.diary_entries
  drop column if exists spotify_track_url,
  drop column if exists spotify_track_title,
  drop column if exists spotify_track_artist,
  drop column if exists spotify_track_album_name,
  drop column if exists spotify_track_artwork_url;

drop function if exists public.next_pair_playlist_display_number();
drop sequence if exists public.pair_spotify_playlist_display_seq;

commit;
