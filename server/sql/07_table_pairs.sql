-- pairs: çift kaydı; milestone tarihleri pair_milestones tablosunda.
-- FK: sql/08_fk_pairs_profiles.sql

create table if not exists public.pairs (
  id uuid primary key default gen_random_uuid(),
  user_a_id uuid not null,
  user_b_id uuid not null,
  inviter_user_id uuid,
  status text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pairs_user_order_chk check (user_a_id < user_b_id),
  constraint pairs_user_pair_unique unique (user_a_id, user_b_id)
);

create index if not exists pairs_status_idx on public.pairs (status);
