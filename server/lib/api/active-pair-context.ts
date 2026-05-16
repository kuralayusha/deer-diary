import type { SupabaseClient } from "@supabase/supabase-js";

export type ActivePairRow = {
  id: string;
  user_a_id: string;
  user_b_id: string;
  inviter_user_id: string | null;
  status: string;
  created_at: string;
  updated_at: string;
};

export type DiarySettingsRow = {
  pair_id: string;
  default_timezone: string;
  owner_milestones_completed_at: string | null;
  owner_diary_prefs_completed_at: string | null;
  updated_at: string;
};

export type ActivePairBundle = {
  pair: ActivePairRow;
  diary_settings: DiarySettingsRow | null;
  display_name_a: string | null;
  display_name_b: string | null;
  relationship_start_on: string | null;
  spotify_playlist_name: string | null;
};

/** Latest active pair for this user (member), with diary_settings and both display names. Service role only. */
export async function loadActivePairBundle(
  admin: SupabaseClient,
  userId: string,
): Promise<ActivePairBundle | null> {
  const fetchActivePairAsMember = async (
    column: "user_a_id" | "user_b_id",
  ): Promise<ActivePairRow | null> => {
    const { data, error } = await admin
      .from("pairs")
      .select("*")
      .eq("status", "active")
      .eq(column, userId)
      .order("created_at", { ascending: false })
      .limit(1);

    if (error) throw new Error(error.message);
    const row = data?.[0];
    return row ? (row as ActivePairRow) : null;
  };

  const pair =
    (await fetchActivePairAsMember("user_a_id")) ??
    (await fetchActivePairAsMember("user_b_id"));

  if (!pair) return null;

  const pairId = pair.id;
  const ua = pair.user_a_id;
  const ub = pair.user_b_id;

  const { data: ds, error: dErr } = await admin
    .from("diary_settings")
    .select("*")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (dErr) throw new Error(dErr.message);

  const { data: sa } = await admin
    .from("profile_settings")
    .select("display_name")
    .eq("user_id", ua)
    .maybeSingle();
  const { data: sb } = await admin
    .from("profile_settings")
    .select("display_name")
    .eq("user_id", ub)
    .maybeSingle();

  const { data: relStart } = await admin
    .from("pair_milestones")
    .select("occurred_on")
    .eq("pair_id", pairId)
    .eq("milestone_type", "relationship_start")
    .order("occurred_on", { ascending: false })
    .limit(1)
    .maybeSingle();

  const { data: playlist } = await admin
    .from("pair_spotify_playlists")
    .select("playlist_name")
    .eq("pair_id", pairId)
    .maybeSingle();

  return {
    pair,
    diary_settings: (ds as DiarySettingsRow | null) ?? null,
    display_name_a: (sa?.display_name as string | null) ?? null,
    display_name_b: (sb?.display_name as string | null) ?? null,
    relationship_start_on: (relStart?.occurred_on as string | null) ?? null,
    spotify_playlist_name: (playlist?.playlist_name as string | null) ?? null,
  };
}
