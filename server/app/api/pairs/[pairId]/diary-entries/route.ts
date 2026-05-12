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

type CreateBody = {
  entry_date: string;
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
  context: { params: Promise<{ pairId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await context.params;
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  const { searchParams } = new URL(request.url);
  const from = searchParams.get("from");
  const to = searchParams.get("to");

  let q = auth.ctx.supabase
    .from("diary_entries")
    .select("*")
    .eq("pair_id", pairId)
    .order("entry_date", { ascending: false });

  if (from) q = q.gte("entry_date", from);
  if (to) q = q.lte("entry_date", to);

  const { data, error } = await q;

  if (error) return jsonError(500, error.message);
  return jsonOk({ diary_entries: data ?? [] });
}

export async function POST(
  request: Request,
  context: { params: Promise<{ pairId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await context.params;
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  let body: CreateBody;
  try {
    body = (await request.json()) as CreateBody;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  if (!body.entry_date) return jsonError(400, "entry_date is required");

  const dailyErr = validatePhotoDailyUrls(body.photo_daily_urls);
  if (dailyErr) return jsonError(400, dailyErr);

  const foodErr = validateOptionalUrlArray(
    "photo_food_urls",
    body.photo_food_urls,
  );
  if (foodErr) return jsonError(400, foodErr);

  const outfitErr = validateOptionalUrlArray(
    "photo_outfit_urls",
    body.photo_outfit_urls,
  );
  if (outfitErr) return jsonError(400, outfitErr);

  const authorId = auth.ctx.user.id;
  const spotifyTrackUrl = cleanNullableText(body.spotify_track_url);

  const row = {
    pair_id: pairId,
    entry_date: body.entry_date,
    author_user_id: authorId,
    mood_stressed_relaxed: clampMoodAxis(body.mood_stressed_relaxed),
    mood_sad_happy: clampMoodAxis(body.mood_sad_happy),
    mood_tired_energetic: clampMoodAxis(body.mood_tired_energetic),
    photo_daily_urls: body.photo_daily_urls ?? [],
    photo_food_urls: body.photo_food_urls ?? [],
    photo_outfit_urls: body.photo_outfit_urls ?? [],
    journal_daily: body.journal_daily ?? null,
    spotify_track_url: spotifyTrackUrl,
    spotify_track_title: spotifyTrackUrl ? cleanNullableText(body.spotify_track_title) : null,
    spotify_track_artist: spotifyTrackUrl ? cleanNullableText(body.spotify_track_artist) : null,
    spotify_track_album_name: spotifyTrackUrl ? cleanNullableText(body.spotify_track_album_name) : null,
    spotify_track_artwork_url: spotifyTrackUrl ? cleanNullableText(body.spotify_track_artwork_url) : null,
  };

  const { data, error } = await auth.ctx.supabase
    .from("diary_entries")
    .insert(row)
    .select()
    .single();

  if (error) {
    if (error.code === "23505") {
      return jsonError(409, "An entry already exists for this date and author");
    }
    return jsonError(500, error.message);
  }

  if (resolveSpotifyTrackUri(body.spotify_track_url ?? null) !== null) {
    await trySyncTrackToPairPlaylist(pairId, data.spotify_track_url);
  }

  return jsonOk({ diary_entry: data }, { status: 201 });
}
