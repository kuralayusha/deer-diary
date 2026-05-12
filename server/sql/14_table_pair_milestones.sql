-- pair_milestones: relationship_start / first_date / first_kiss / custom tarihleri.
-- FK: sql/15_fk_pair_milestones_pairs.sql

create table if not exists public.pair_milestones (
  id uuid primary key default gen_random_uuid(),
  pair_id uuid not null,
  milestone_type text not null,
  occurred_on date not null,
  title text,
  created_at timestamptz not null default now(),
  constraint pair_milestones_type_chk
    check (milestone_type in ('relationship_start', 'first_date', 'first_kiss', 'custom'))
);

create index if not exists pair_milestones_pair_idx on public.pair_milestones (pair_id);
create index if not exists pair_milestones_type_idx on public.pair_milestones (milestone_type);
