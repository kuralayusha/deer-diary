-- diary_entries -> pairs, profiles (yazar)

alter table public.diary_entries
  drop constraint if exists diary_entries_pair_id_fkey;

alter table public.diary_entries
  add constraint diary_entries_pair_id_fkey
  foreign key (pair_id) references public.pairs (id) on delete cascade;

alter table public.diary_entries
  drop constraint if exists diary_entries_author_user_id_fkey;

alter table public.diary_entries
  add constraint diary_entries_author_user_id_fkey
  foreign key (author_user_id) references public.profiles (id) on delete restrict;
