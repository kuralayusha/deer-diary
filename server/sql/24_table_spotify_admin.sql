-- Singleton admin Spotify OAuth tokens (server-side only; RLS blocks anon/authenticated).
-- Used for playlist creation and track search on behalf of the app.

create table if not exists public.spotify_admin (
  id smallint primary key default 1,
  constraint spotify_admin_singleton_chk check (id = 1),
  access_token text,
  refresh_token text,
  expires_at timestamptz,
  scope text,
  token_type text,
  spotify_user_id text,
  updated_at timestamptz not null default now()
);

comment on table public.spotify_admin is
  'Single row: Spotify OAuth tokens for server-side API (Authorization Code + refresh).';
