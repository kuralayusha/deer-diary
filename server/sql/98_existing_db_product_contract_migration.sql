-- Existing database migration to the current Gammy-Diary product contract.
--
-- Intended for already-running Supabase databases that may contain older
-- product fields / checks. Fresh installs should use 01-30 instead.
--
-- Covers:
--   - Daily / food / outfit photo arrays are optional and may be empty.
--   - Reveal timing columns and checks are removed.
--   - journal_highlight / journal_lowlight are archived, then dropped.
--   - Pair invite rows are normalized toward deterministic per-user codes.
--   - Anniversary / unsupported milestones are archived, then removed.
--   - Spotify playlist display names are normalized to:
--       Deer Diary - UserA & UserB
--
-- RLS note:
--   The target reveal contract is enforced by API/service-role reads: a user can
--   read a target day after they have their own entry for that date. Existing RLS
--   policies remain pair-scoped and do not reference reveal_timing/reveal_delay_days,
--   so this migration does not need to rewrite RLS policies.

begin;

create extension if not exists pgcrypto;

create or replace function pg_temp.gammy_invite_code(p_user_id uuid)
returns text
language sql
immutable
as $$
  select string_agg(
    substr(
      'ABCDEFGHJKLMNPQRSTUVWXYZ23456789',
      (get_byte(digest('pair-invite:' || p_user_id::text, 'sha256'), gs.i) % 32) + 1,
      1
    ),
    '' order by gs.i
  )
  from generate_series(0, 7) as gs(i);
$$;

-- 1) Drop legacy CHECK constraints that enforce old product fields.
do $$
declare
  r record;
begin
  if to_regclass('public.diary_entries') is not null then
    for r in
      select c.conname
      from pg_constraint c
      where c.conrelid = 'public.diary_entries'::regclass
        and c.contype = 'c'
        and (
          lower(pg_get_constraintdef(c.oid)) like '%photo_daily_urls%'
          or lower(pg_get_constraintdef(c.oid)) like '%journal_highlight%'
          or lower(pg_get_constraintdef(c.oid)) like '%journal_lowlight%'
        )
    loop
      execute format('alter table public.diary_entries drop constraint if exists %I', r.conname);
    end loop;
  end if;

  if to_regclass('public.diary_settings') is not null then
    for r in
      select c.conname
      from pg_constraint c
      where c.conrelid = 'public.diary_settings'::regclass
        and c.contype = 'c'
        and (
          lower(pg_get_constraintdef(c.oid)) like '%reveal_timing%'
          or lower(pg_get_constraintdef(c.oid)) like '%reveal_delay_days%'
        )
    loop
      execute format('alter table public.diary_settings drop constraint if exists %I', r.conname);
    end loop;
  end if;

  if to_regclass('public.pair_invites') is not null then
    for r in
      select c.conname
      from pg_constraint c
      where c.conrelid = 'public.pair_invites'::regclass
        and c.contype = 'c'
        and (
          lower(pg_get_constraintdef(c.oid)) like '%status%'
          or lower(pg_get_constraintdef(c.oid)) like '%invite_code%'
        )
    loop
      execute format('alter table public.pair_invites drop constraint if exists %I', r.conname);
    end loop;
  end if;
end $$;

-- 2) Preserve removed journal fields before dropping them from the product table.
do $$
declare
  has_highlight boolean;
  has_lowlight boolean;
  highlight_expr text;
  lowlight_expr text;
  where_expr text;
begin
  if to_regclass('public.diary_entries') is null then
    return;
  end if;

  select exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'diary_entries'
      and column_name = 'journal_highlight'
  ) into has_highlight;

  select exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'diary_entries'
      and column_name = 'journal_lowlight'
  ) into has_lowlight;

  if has_highlight or has_lowlight then
    create table if not exists public.migration_legacy_diary_entry_notes_archive (
      entry_id uuid primary key,
      pair_id uuid,
      author_user_id uuid,
      entry_date date,
      journal_highlight text,
      journal_lowlight text,
      archived_at timestamptz not null default now(),
      source_table text not null default 'diary_entries',
      source_snapshot jsonb not null
    );

    highlight_expr := case when has_highlight then 'de.journal_highlight' else 'null::text' end;
    lowlight_expr := case when has_lowlight then 'de.journal_lowlight' else 'null::text' end;
    where_expr := concat_ws(
      ' or ',
      case when has_highlight then 'de.journal_highlight is not null' end,
      case when has_lowlight then 'de.journal_lowlight is not null' end
    );

    execute format(
      'insert into public.migration_legacy_diary_entry_notes_archive
         (entry_id, pair_id, author_user_id, entry_date, journal_highlight, journal_lowlight, source_snapshot)
       select de.id, de.pair_id, de.author_user_id, de.entry_date, %s, %s, to_jsonb(de)
       from public.diary_entries de
       where %s
       on conflict (entry_id) do update
       set journal_highlight = excluded.journal_highlight,
           journal_lowlight = excluded.journal_lowlight,
           source_snapshot = excluded.source_snapshot,
           archived_at = now()',
      highlight_expr,
      lowlight_expr,
      where_expr
    );
  end if;
end $$;

alter table if exists public.diary_entries
  drop column if exists journal_highlight,
  drop column if exists journal_lowlight;

-- Store the selected Spotify track snapshot on diary_entries so read screens do
-- not need a second Spotify lookup just to render title / artist / artwork.
alter table if exists public.diary_entries
  add column if not exists spotify_track_title text,
  add column if not exists spotify_track_artist text,
  add column if not exists spotify_track_album_name text,
  add column if not exists spotify_track_artwork_url text;

-- 3) Photo arrays remain NOT NULL with empty-array defaults; empty is valid.
do $$
declare
  col text;
begin
  if to_regclass('public.diary_entries') is null then
    return;
  end if;

  foreach col in array array['photo_daily_urls', 'photo_food_urls', 'photo_outfit_urls']
  loop
    if exists (
      select 1
      from information_schema.columns
      where table_schema = 'public'
        and table_name = 'diary_entries'
        and column_name = col
    ) then
      execute format(
        'update public.diary_entries set %I = array[]::text[] where %I is null',
        col,
        col
      );
      execute format(
        'alter table public.diary_entries alter column %I set default array[]::text[]',
        col
      );
      execute format(
        'alter table public.diary_entries alter column %I set not null',
        col
      );
    end if;
  end loop;
end $$;

-- 4) Remove reveal timing contract from diary_settings.
alter table if exists public.diary_settings
  add column if not exists owner_milestones_completed_at timestamptz,
  add column if not exists owner_diary_prefs_completed_at timestamptz;

alter table if exists public.diary_settings
  drop column if exists reveal_timing,
  drop column if exists reveal_delay_days;

do $$
begin
  if to_regclass('public.diary_settings') is not null then
    execute $comment$
      comment on column public.diary_settings.owner_milestones_completed_at is
        'Davet sahibi milestone stepper tamamlanınca set edilir.'
    $comment$;
    execute $comment$
      comment on column public.diary_settings.owner_diary_prefs_completed_at is
        'Davet sahibi diary settings stepper tamamlanınca set edilir; ikisi dolu → pair-diary modu.'
    $comment$;
  end if;
end $$;

-- 5) Normalize pair invites to deterministic per-inviter codes.
--    Collision handling: if two inviters hash to the same 8-char code, this
--    migration revokes their pending rows instead of assigning a non-contract code.
--    That should be extremely rare; inspect NOTICE output before retrying invite flow.
do $$
declare
  collision_count integer := 0;
begin
  if to_regclass('public.pair_invites') is null then
    return;
  end if;

  if not exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'pair_invites'
      and column_name = 'invite_code'
  ) then
    return;
  end if;

  update public.pair_invites
  set invite_code = pg_temp.gammy_invite_code(inviter_user_id) || '-missing-' || replace(id::text, '-', '')
  where (invite_code is null or btrim(invite_code) = '')
    and inviter_user_id is not null;

  update public.pair_invites
  set status = 'expired'
  where status = 'pending'
    and expires_at is not null
    and expires_at <= now();

  update public.pair_invites
  set status = 'revoked'
  where status is null
     or status not in ('pending', 'accepted', 'expired', 'revoked');

  create temp table _gammy_invite_targets on commit drop as
  with base as (
    select
      pi.id,
      pi.inviter_user_id,
      pg_temp.gammy_invite_code(pi.inviter_user_id) as target_code,
      row_number() over (
        partition by pi.inviter_user_id
        order by
          (pi.status = 'pending' and (pi.expires_at is null or pi.expires_at > now())) desc,
          pi.created_at desc nulls last,
          pi.id
      ) as rn
    from public.pair_invites pi
    where pi.inviter_user_id is not null
  ),
  collisions as (
    select target_code
    from base
    group by target_code
    having count(distinct inviter_user_id) > 1
  )
  select
    base.*,
    collisions.target_code is not null as target_collision
  from base
  left join collisions using (target_code);

  select count(distinct inviter_user_id)
  into collision_count
  from _gammy_invite_targets
  where target_collision;

  if collision_count > 0 then
    raise notice
      'Pair invite deterministic-code collision for % inviter(s); pending rows for those inviters are revoked for manual inspection.',
      collision_count;
  end if;

  update public.pair_invites pi
  set
    invite_code = t.target_code || '-legacy-' || replace(pi.id::text, '-', ''),
    status = case when pi.status = 'pending' then 'revoked' else pi.status end,
    accepted_by_user_id = case when pi.status = 'pending' then null else pi.accepted_by_user_id end
  from _gammy_invite_targets t
  where pi.id = t.id
    and (t.rn > 1 or t.target_collision);

  update public.pair_invites pi
  set
    invite_code = pi.invite_code || '-displaced-' || replace(pi.id::text, '-', ''),
    status = case when pi.status = 'pending' then 'revoked' else pi.status end
  from _gammy_invite_targets t
  where t.rn = 1
    and not t.target_collision
    and pi.id <> t.id
    and pi.invite_code = t.target_code;

  update public.pair_invites pi
  set invite_code = t.target_code
  from _gammy_invite_targets t
  where pi.id = t.id
    and t.rn = 1
    and not t.target_collision;

  with ranked as (
    select
      id,
      row_number() over (partition by invite_code order by created_at desc nulls last, id) as rn
    from public.pair_invites
  )
  update public.pair_invites pi
  set
    invite_code = pi.invite_code || '-dedup-' || replace(pi.id::text, '-', ''),
    status = case when pi.status = 'pending' then 'revoked' else pi.status end
  from ranked r
  where pi.id = r.id
    and r.rn > 1;
end $$;

do $$
begin
  if to_regclass('public.pair_invites') is null then
    return;
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.pair_invites'::regclass
      and conname = 'pair_invites_invite_code_key'
      and contype = 'u'
  ) then
    alter table public.pair_invites
      add constraint pair_invites_invite_code_key unique (invite_code);
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.pair_invites'::regclass
      and conname = 'pair_invites_status_chk'
      and contype = 'c'
  ) then
    alter table public.pair_invites
      add constraint pair_invites_status_chk
      check (status in ('pending', 'accepted', 'expired', 'revoked'));
  end if;

  comment on column public.pair_invites.invite_code is
    'Deterministic per inviter user id; generated from sha256(pair-invite:{user_id}) and reused while unpaired.';
end $$;

-- 6) Remove unsupported anniversary milestones while preserving an audit archive.
do $$
declare
  r record;
begin
  if to_regclass('public.pair_milestones') is null then
    return;
  end if;

  create table if not exists public.migration_legacy_pair_milestones_archive (
    milestone_id uuid primary key,
    pair_id uuid,
    milestone_type text,
    occurred_on date,
    title text,
    archived_reason text not null,
    archived_at timestamptz not null default now(),
    source_table text not null default 'pair_milestones',
    source_snapshot jsonb not null
  );

  insert into public.migration_legacy_pair_milestones_archive
    (milestone_id, pair_id, milestone_type, occurred_on, title, archived_reason, source_snapshot)
  select
    pm.id,
    pm.pair_id,
    pm.milestone_type,
    pm.occurred_on,
    pm.title,
    case
      when pm.milestone_type = 'anniversary' then 'anniversary_removed_from_product_contract'
      else 'unsupported_milestone_type_removed_from_product_contract'
    end,
    to_jsonb(pm)
  from public.pair_milestones pm
  where pm.milestone_type = 'anniversary'
     or pm.milestone_type not in ('relationship_start', 'first_date', 'first_kiss', 'custom')
  on conflict (milestone_id) do update
  set archived_reason = excluded.archived_reason,
      source_snapshot = excluded.source_snapshot,
      archived_at = now();

  delete from public.pair_milestones
  where milestone_type = 'anniversary'
     or milestone_type not in ('relationship_start', 'first_date', 'first_kiss', 'custom');

  for r in
    select c.conname
    from pg_constraint c
    where c.conrelid = 'public.pair_milestones'::regclass
      and c.contype = 'c'
      and (
        lower(pg_get_constraintdef(c.oid)) like '%milestone_type%'
        or lower(pg_get_constraintdef(c.oid)) like '%anniversary%'
      )
  loop
    execute format('alter table public.pair_milestones drop constraint if exists %I', r.conname);
  end loop;

  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.pair_milestones'::regclass
      and conname = 'pair_milestones_type_chk'
      and contype = 'c'
  ) then
    alter table public.pair_milestones
      add constraint pair_milestones_type_chk
      check (milestone_type in ('relationship_start', 'first_date', 'first_kiss', 'custom'));
  end if;
end $$;

-- 7) Remove old playlist display sequence artifacts and normalize stored names.
drop function if exists public.next_pair_playlist_display_number();
drop sequence if exists public.pair_spotify_playlist_display_seq;

do $$
begin
  if to_regclass('public.pair_spotify_playlists') is null
     or to_regclass('public.pairs') is null
     or to_regclass('public.profile_settings') is null then
    return;
  end if;

  update public.pair_spotify_playlists psp
  set
    playlist_name = 'Deer Diary - '
      || coalesce(nullif(btrim(ps_a.display_name), ''), 'User A')
      || ' & '
      || coalesce(nullif(btrim(ps_b.display_name), ''), 'User B'),
    updated_at = now()
  from public.pairs p
  left join public.profile_settings ps_a on ps_a.user_id = p.user_a_id
  left join public.profile_settings ps_b on ps_b.user_id = p.user_b_id
  where p.id = psp.pair_id
    and psp.playlist_name is distinct from (
      'Deer Diary - '
      || coalesce(nullif(btrim(ps_a.display_name), ''), 'User A')
      || ' & '
      || coalesce(nullif(btrim(ps_b.display_name), ''), 'User B')
    );

  comment on column public.pair_spotify_playlists.playlist_name is
    'Backend-generated display name: Deer Diary - {UserA & UserB}. Existing rows are normalized best-effort from profile_settings.display_name.';
end $$;

commit;
