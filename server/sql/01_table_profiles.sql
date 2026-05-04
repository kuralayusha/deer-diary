-- profiles: public kullanıcı satırı (auth.users ile eşleşir).
-- FK: sql/02_fk_profiles_auth_users.sql

create table if not exists public.profiles (
  id uuid primary key,
  email text not null,
  email_verified boolean not null default false,
  primary_auth_provider text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists profiles_email_idx on public.profiles (email);
