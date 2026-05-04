-- pairs üye ve davet alanları -> profiles

alter table public.pairs
  drop constraint if exists pairs_user_a_id_fkey;

alter table public.pairs
  add constraint pairs_user_a_id_fkey
  foreign key (user_a_id) references public.profiles (id) on delete restrict;

alter table public.pairs
  drop constraint if exists pairs_user_b_id_fkey;

alter table public.pairs
  add constraint pairs_user_b_id_fkey
  foreign key (user_b_id) references public.profiles (id) on delete restrict;

alter table public.pairs
  drop constraint if exists pairs_inviter_user_id_fkey;

alter table public.pairs
  add constraint pairs_inviter_user_id_fkey
  foreign key (inviter_user_id) references public.profiles (id) on delete set null;
