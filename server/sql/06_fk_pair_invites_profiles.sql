-- pair_invites -> profiles (davet eden / kabul eden)

alter table public.pair_invites
  drop constraint if exists pair_invites_inviter_user_id_fkey;

alter table public.pair_invites
  add constraint pair_invites_inviter_user_id_fkey
  foreign key (inviter_user_id) references public.profiles (id) on delete cascade;

alter table public.pair_invites
  drop constraint if exists pair_invites_accepted_by_user_id_fkey;

alter table public.pair_invites
  add constraint pair_invites_accepted_by_user_id_fkey
  foreign key (accepted_by_user_id) references public.profiles (id) on delete set null;
