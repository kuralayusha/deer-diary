-- pair_milestones: first kiss, anniversary, relationship_start vb. (pairs üzerinde sütun yok).
-- FK: sql/15_fk_pair_milestones_pairs.sql

create table if not exists public.pair_milestones (
  id uuid primary key default gen_random_uuid(),
  pair_id uuid not null,
  milestone_type text not null,
  occurred_on date not null,
  title text,
  created_at timestamptz not null default now()
);

create index if not exists pair_milestones_pair_idx on public.pair_milestones (pair_id);
create index if not exists pair_milestones_type_idx on public.pair_milestones (milestone_type);
