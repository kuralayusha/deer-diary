import { computePairDashboard, type DiaryEntryDashboardRow } from "@/lib/dashboard/computePairDashboard";
import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function isUuid(value: string): boolean {
  return UUID_RE.test(value);
}

export async function GET(_request: Request, ctx: { params: Promise<{ pairId: string }> }) {
  const auth = await getAuthContext(_request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await ctx.params;
  if (!isUuid(pairId)) return jsonError(400, "Invalid pair id");

  const uid = auth.ctx.user.id;
  const admin = createServiceRoleClient();

  const pair = await getPairForMember(admin, pairId, uid);
  if (!pair) return jsonError(404, "Pair not found");

  const { data: ds, error: dsErr } = await admin
    .from("diary_settings")
    .select("default_timezone, owner_milestones_completed_at, owner_diary_prefs_completed_at")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (dsErr) return jsonError(500, dsErr.message);
  if (!ds) return jsonError(404, "diary_settings missing for pair");

  if (!ds.owner_milestones_completed_at || !ds.owner_diary_prefs_completed_at) {
    return jsonError(428, "Pair setup not complete");
  }

  const { data: entriesRaw, error: entriesErr } = await admin
    .from("diary_entries")
    .select(
      [
        "entry_date",
        "author_user_id",
        "mood_stressed_relaxed",
        "mood_sad_happy",
        "mood_tired_energetic",
        "photo_daily_urls",
        "photo_food_urls",
        "photo_outfit_urls",
        "spotify_track_url",
        "spotify_track_title",
        "spotify_track_artist",
        "spotify_track_album_name",
        "spotify_track_artwork_url",
        "submitted_at",
      ].join(", "),
    )
    .eq("pair_id", pairId);

  if (entriesErr) return jsonError(500, entriesErr.message);

  const { data: playlistRow, error: plErr } = await admin
    .from("pair_spotify_playlists")
    .select("spotify_playlist_id, playlist_name")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (plErr) return jsonError(500, plErr.message);

  const entries = (entriesRaw ?? []) as unknown as DiaryEntryDashboardRow[];

  const payload = computePairDashboard({
    entries,
    userAId: pair.user_a_id,
    userBId: pair.user_b_id,
    defaultTimezone: typeof ds.default_timezone === "string" ? ds.default_timezone : null,
    playlist: playlistRow
      ? {
          spotify_playlist_id:
            typeof playlistRow.spotify_playlist_id === "string" ? playlistRow.spotify_playlist_id : null,
          playlist_name: typeof playlistRow.playlist_name === "string" ? playlistRow.playlist_name : null,
        }
      : null,
  });

  return jsonOk(payload, {
    headers: {
      "Cache-Control": "private, no-store, max-age=0, must-revalidate",
    },
  });
}
