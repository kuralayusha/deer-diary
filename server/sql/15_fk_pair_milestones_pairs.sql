-- pair_milestones.pair_id -> pairs.id

alter table public.pair_milestones
  drop constraint if exists pair_milestones_pair_id_fkey;

alter table public.pair_milestones
  add constraint pair_milestones_pair_id_fkey
  foreign key (pair_id) references public.pairs (id) on delete cascade;
