-- diary_settings: çift başına günlük / reveal ayarları.
-- FK: sql/10_fk_diary_settings_pairs.sql

create table if not exists public.diary_settings (
  pair_id uuid primary key,
  reveal_timing text not null,
  default_timezone text not null,
  updated_at timestamptz not null default now()
);
