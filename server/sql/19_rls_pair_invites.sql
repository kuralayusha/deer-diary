-- pair_invites: oturum açmış kullanıcı kendi davet satırını ekler; kendi gönderdiği / kabul ettiği satırları okur.
-- `GET/POST /api/pair-invites` kullanıcı JWT kullanır.
-- Preview / accept route’larında service_role kullanıldığı için bu politikaları aşar.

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
