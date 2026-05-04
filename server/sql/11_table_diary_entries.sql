-- diary_entries: kişi başı günlük satırı; fotoğraflar çoklu URL dizisi.
-- FK: sql/12_fk_diary_entries_pairs_profiles.sql
-- CHECK: sql/13_constraints_diary_entries_photo_arrays.sql

create table if not exists public.diary_entries (
  id uuid primary key default gen_random_uuid(),
  pair_id uuid not null,
  entry_date date not null,
  author_user_id uuid not null,
  mood_score smallint,
  photo_daily_urls text[] not null default array[]::text[],
  photo_food_urls text[] not null default array[]::text[],
  photo_outfit_urls text[] not null default array[]::text[],
  journal_highlight text,
  journal_lowlight text,
  spotify_track_url text,
  submitted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint diary_entries_pair_date_author_unique unique (pair_id, entry_date, author_user_id)
);

create index if not exists diary_entries_pair_entry_date_idx on public.diary_entries (pair_id, entry_date);
create index if not exists diary_entries_author_idx on public.diary_entries (author_user_id);
