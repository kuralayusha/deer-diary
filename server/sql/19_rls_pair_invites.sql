-- pair_invites: oturum açmış kullanıcı kendi gönderdiği / kabul ettiği satırları okur.
-- Deterministik kod üretimi ve accept/preview route’ları service_role kullanır.

alter table public.pair_invites enable row level security;

drop policy if exists "pair_invites_insert_own" on public.pair_invites;
drop policy if exists "pair_invites_select_own" on public.pair_invites;

create policy "pair_invites_insert_own"
  on public.pair_invites for insert
  with check ((select auth.uid()) = inviter_user_id);

create policy "pair_invites_select_own"
  on public.pair_invites for select
  using (
    (select auth.uid()) = inviter_user_id
    or (select auth.uid()) = accepted_by_user_id
  );
