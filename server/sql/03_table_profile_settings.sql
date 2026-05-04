-- profile_settings: kullanıcı tercihleri (1:1 profiles).
-- FK: sql/04_fk_profile_settings_profiles.sql

create table if not exists public.profile_settings (
  user_id uuid primary key,
  display_name text not null,
  avatar_url text,
  language text not null default 'en',
  iana_timezone text not null default 'UTC',
  updated_at timestamptz not null default now()
);
