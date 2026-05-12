import {
  clampMoodAxis,
  validateOptionalUrlArray,
  validatePhotoDailyUrls,
} from "@/lib/api/diary-entry-validation";
import { getPairForMember } from "@/lib/api/pair-access";
import { resolveSpotifyTrackUri } from "@/lib/spotify/parse-track-uri";
import { trySyncTrackToPairPlaylist } from "@/lib/spotify/service";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type PatchBody = {
  entry_date?: string;
  mood_stressed_relaxed?: number | null;
  mood_sad_happy?: number | null;
  mood_tired_energetic?: number | null;
  photo_daily_urls?: string[];
  photo_food_urls?: string[];
  photo_outfit_urls?: string[];
  journal_daily?: string | null;
  spotify_track_url?: string | null;
  spotify_track_title?: string | null;
  spotify_track_artist?: string | null;
  spotify_track_album_name?: string | null;
  spotify_track_artwork_url?: string | null;
};

function cleanNullableText(value: string | null | undefined): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : null;
}

export async function GET(
  request: Request,
  context: { params: Promise<{ pairId: string; entryId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId, entryId } = await context.params;
  if (entryId === "detail") return jsonError(404, "Diary entry not found");
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  const { data, error } = await auth.ctx.supabase
    .from("diary_entries")
    .select("*")
    .eq("id", entryId)
    .eq("pair_id", pairId)
    .maybeSingle();

  if (error) return jsonError(500, error.message);
  if (!data) return jsonError(404, "Diary entry not found");

  return jsonOk({ diary_entry: data });
}

export async function PATCH(
  request: Request,
  context: { params: Promise<{ pairId: string; entryId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId, entryId } = await context.params;
  if (entryId === "detail") return jsonError(404, "Diary entry not found");
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  const { data: existing, error: exErr } = await auth.ctx.supabase
    .from("diary_entries")
    .select("*")
    .eq("id", entryId)
    .eq("pair_id", pairId)
    .maybeSingle();

  if (exErr) return jsonError(500, exErr.message);
  if (!existing) return jsonError(404, "Diary entry not found");

  if (existing.author_user_id !== auth.ctx.user.id) {
    return jsonError(403, "Only the author can update this entry");
  }

  let body: PatchBody;
  try {
    body = (await request.json()) as PatchBody;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const updates: Record<string, unknown> = {};

  if (body.entry_date !== undefined) updates.entry_date = body.entry_date;
  if (body.mood_stressed_relaxed !== undefined) {
    updates.mood_stressed_relaxed = clampMoodAxis(body.mood_stressed_relaxed);
  }
  if (body.mood_sad_happy !== undefined) {
    updates.mood_sad_happy = clampMoodAxis(body.mood_sad_happy);
  }
  if (body.mood_tired_energetic !== undefined) {
    updates.mood_tired_energetic = clampMoodAxis(body.mood_tired_energetic);
  }
  if (body.journal_daily !== undefined) {
    updates.journal_daily = body.journal_daily;
  }
  if (body.spotify_track_url !== undefined) {
    const spotifyTrackUrl = cleanNullableText(body.spotify_track_url);
    updates.spotify_track_url = spotifyTrackUrl;
    updates.spotify_track_title = spotifyTrackUrl ? cleanNullableText(body.spotify_track_title) : null;
    updates.spotify_track_artist = spotifyTrackUrl ? cleanNullableText(body.spotify_track_artist) : null;
    updates.spotify_track_album_name = spotifyTrackUrl ? cleanNullableText(body.spotify_track_album_name) : null;
    updates.spotify_track_artwork_url = spotifyTrackUrl ? cleanNullableText(body.spotify_track_artwork_url) : null;
  }

  if (body.photo_daily_urls !== undefined) {
    const dailyErr = validatePhotoDailyUrls(body.photo_daily_urls);
    if (dailyErr) return jsonError(400, dailyErr);
    updates.photo_daily_urls = body.photo_daily_urls;
  }

  if (body.photo_food_urls !== undefined) {
    const foodErr = validateOptionalUrlArray(
      "photo_food_urls",
      body.photo_food_urls,
    );
    if (foodErr) return jsonError(400, foodErr);
    updates.photo_food_urls = body.photo_food_urls;
  }

  if (body.photo_outfit_urls !== undefined) {
    const outfitErr = validateOptionalUrlArray(
      "photo_outfit_urls",
      body.photo_outfit_urls,
    );
    if (outfitErr) return jsonError(400, outfitErr);
    updates.photo_outfit_urls = body.photo_outfit_urls;
  }

  if (Object.keys(updates).length === 0) {
    return jsonError(400, "No fields to update");
  }

  updates.updated_at = new Date().toISOString();

  const { data, error } = await auth.ctx.supabase
    .from("diary_entries")
    .update(updates)
    .eq("id", entryId)
    .eq("pair_id", pairId)
    .select()
    .single();

  if (error) return jsonError(500, error.message);

  if (
    "spotify_track_url" in body
    && resolveSpotifyTrackUri(body.spotify_track_url ?? null) !== null
  ) {
    await trySyncTrackToPairPlaylist(pairId, data.spotify_track_url);
  }

  return jsonOk({ diary_entry: data });
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ pairId: string; entryId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId, entryId } = await context.params;
  if (entryId === "detail") return jsonError(404, "Diary entry not found");
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  const { data: existing, error: exErr } = await auth.ctx.supabase
    .from("diary_entries")
    .select("author_user_id")
    .eq("id", entryId)
    .eq("pair_id", pairId)
    .maybeSingle();

  if (exErr) return jsonError(500, exErr.message);
  if (!existing) return jsonError(404, "Diary entry not found");

  if (existing.author_user_id !== auth.ctx.user.id) {
    return jsonError(403, "Only the author can delete this entry");
  }

  const { error } = await auth.ctx.supabase
    .from("diary_entries")
    .delete()
    .eq("id", entryId)
    .eq("pair_id", pairId);

  if (error) return jsonError(500, error.message);
  return new Response(null, { status: 204 });
}
