-- Only for databases created before this change. Run before deploying the new server.

-- Accepting an invite touches pairs, diary_settings and pair_invites. Doing it in
-- one function means a failure halfway cannot leave a half-made pair, or delete the
-- old pair without creating the new one. Called only by the API (service_role).
-- Returns {pair, pair_invite} on success, or {error: <code>} without changing anything.

create or replace function public.accept_pair_invite(
  p_code text,
  p_accepter uuid,
  p_replace boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inviter uuid;
  v_invite public.pair_invites%rowtype;
  v_pair public.pairs%rowtype;
  v_a uuid;
  v_b uuid;
begin
  if not exists (select 1 from profiles where id = p_accepter) then
    return jsonb_build_object('error', 'profile_missing');
  end if;

  select inviter_user_id into v_inviter from pair_invites where invite_code = p_code;
  if v_inviter is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_inviter = p_accepter then
    return jsonb_build_object('error', 'own_invite');
  end if;

  v_a := least(v_inviter, p_accepter);
  v_b := greatest(v_inviter, p_accepter);

  -- Serialise everything that pairs either of these two users (fixed order, no deadlock).
  perform pg_advisory_xact_lock(hashtext(v_a::text));
  perform pg_advisory_xact_lock(hashtext(v_b::text));

  select * into v_invite from pair_invites where invite_code = p_code for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_invite.status <> 'pending' then
    return jsonb_build_object('error', 'not_pending');
  end if;
  if v_invite.expires_at is not null and v_invite.expires_at < now() then
    return jsonb_build_object('error', 'expired');
  end if;
  if exists (select 1 from pairs where user_a_id = v_a and user_b_id = v_b) then
    return jsonb_build_object('error', 'pair_exists');
  end if;
  if exists (
    select 1 from pairs
    where status = 'active' and v_inviter in (user_a_id, user_b_id)
  ) then
    return jsonb_build_object('error', 'inviter_paired');
  end if;
  if exists (
    select 1 from pairs
    where status = 'active' and p_accepter in (user_a_id, user_b_id)
  ) then
    if not coalesce(p_replace, false) then
      return jsonb_build_object('error', 'confirmation_required');
    end if;
    -- The app warns that this permanently deletes the old shared diary.
    delete from pairs where status = 'active' and p_accepter in (user_a_id, user_b_id);
  end if;

  insert into pairs (user_a_id, user_b_id, inviter_user_id, status)
  values (v_a, v_b, v_inviter, 'active')
  returning * into v_pair;

  insert into diary_settings (pair_id, default_timezone) values (v_pair.id, 'UTC');

  update pair_invites
  set status = 'accepted', accepted_by_user_id = p_accepter
  where id = v_invite.id
  returning * into v_invite;

  update pair_invites
  set status = 'revoked'
  where inviter_user_id = p_accepter and status = 'pending';

  return jsonb_build_object('pair', to_jsonb(v_pair), 'pair_invite', to_jsonb(v_invite));
end;
$$;

-- Supabase grants new functions to anon/authenticated by default; take that back,
-- otherwise a client could accept on behalf of any user id.
revoke all on function public.accept_pair_invite(text, uuid, boolean) from public, anon, authenticated;
grant execute on function public.accept_pair_invite(text, uuid, boolean) to service_role;
