-- diary_entries: kişi başı günlük satırı; fotoğraflar çoklu URL dizisi.
-- FK: sql/12_fk_diary_entries_pairs_profiles.sql
-- CHECK: sql/13_constraints_diary_entries_photo_arrays.sql

create table if not exists public.diary_entries (
  id uuid primary key default gen_random_uuid(),
  pair_id uuid not null,
  entry_date date not null,
  author_user_id uuid not null,
  mood_stressed_relaxed smallint not null default 5,
  mood_sad_happy smallint not null default 5,
  mood_tired_energetic smallint not null default 5,
  photo_daily_urls text[] not null default array[]::text[],
  photo_food_urls text[] not null default array[]::text[],
  photo_outfit_urls text[] not null default array[]::text[],
  journal_daily text,
  spotify_track_url text,
  spotify_track_title text,
  spotify_track_artist text,
  spotify_track_album_name text,
  spotify_track_artwork_url text,
  submitted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint diary_entries_mood_stressed_relaxed_range check (mood_stressed_relaxed between 0 and 10),
  constraint diary_entries_mood_sad_happy_range check (mood_sad_happy between 0 and 10),
  constraint diary_entries_mood_tired_energetic_range check (mood_tired_energetic between 0 and 10),
  constraint diary_entries_pair_date_author_unique unique (pair_id, entry_date, author_user_id)
);

create index if not exists diary_entries_pair_entry_date_idx on public.diary_entries (pair_id, entry_date);
create index if not exists diary_entries_author_idx on public.diary_entries (author_user_id);
