-- diary_settings.pair_id -> pairs.id

alter table public.diary_settings
  drop constraint if exists diary_settings_pair_id_fkey;

alter table public.diary_settings
  add constraint diary_settings_pair_id_fkey
  foreign key (pair_id) references public.pairs (id) on delete cascade;
