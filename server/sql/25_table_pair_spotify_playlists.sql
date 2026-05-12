-- One Spotify playlist per pair (owned by spotify_admin account).

create table if not exists public.pair_spotify_playlists (
  pair_id uuid not null primary key
    references public.pairs (id) on delete cascade,
  spotify_playlist_id text not null,
  playlist_name text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists pair_spotify_playlists_playlist_id_idx
  on public.pair_spotify_playlists (spotify_playlist_id);

comment on table public.pair_spotify_playlists is
  'Maps each pair to a Spotify playlist id under the admin Spotify user. playlist_name uses Deer Diary - {UserA & UserB}.';
