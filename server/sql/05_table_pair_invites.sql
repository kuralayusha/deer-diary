-- pair_invites: deterministik kullanıcı davet kodu / akışı.
-- FK: sql/06_fk_pair_invites_profiles.sql

create table if not exists public.pair_invites (
  id uuid primary key default gen_random_uuid(),
  invite_code text not null,
  inviter_user_id uuid not null,
  status text not null,
  accepted_by_user_id uuid,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  constraint pair_invites_invite_code_key unique (invite_code)
);

create index if not exists pair_invites_inviter_idx on public.pair_invites (inviter_user_id);
create index if not exists pair_invites_status_idx on public.pair_invites (status);
