import { buildDiaryTimeline } from "@/lib/api/build-diary-timeline";
import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const mediaBucket = process.env.SUPABASE_DIARY_MEDIA_BUCKET ?? "diary-media";
const signedReadTtlSeconds = Number(process.env.SUPABASE_SIGNED_READ_TTL_SECONDS ?? "3600");

type DiaryEntryRow = {
  id: string;
  pair_id: string;
  entry_date: string;
  author_user_id: string;
  mood_stressed_relaxed: number;
  mood_sad_happy: number;
  mood_tired_energetic: number;
  photo_daily_urls: string[];
  photo_food_urls: string[];
  photo_outfit_urls: string[];
  journal_daily: string | null;
  spotify_track_url: string | null;
  spotify_track_title: string | null;
  spotify_track_artist: string | null;
  spotify_track_album_name: string | null;
  spotify_track_artwork_url: string | null;
  submitted_at: string;
  created_at: string;
  updated_at: string;
};

type DecoratedDiaryEntryRow = DiaryEntryRow & {
  photo_daily_urls: string[];
  photo_food_urls: string[];
  photo_outfit_urls: string[];
};

function parseStorageValue(raw: string): { bucket: string; path: string } | null {
  const v = raw.trim();
  if (!v || v.startsWith("http://") || v.startsWith("https://")) return null;
  const slash = v.indexOf("/");
  if (slash <= 0) return null;
  return { bucket: v.slice(0, slash), path: v.slice(slash + 1) };
}

async function toRenderableUrl(
  admin: ReturnType<typeof createServiceRoleClient>,
  raw: string,
): Promise<string> {
  const parsed = parseStorageValue(raw);
  if (!parsed) return raw;
  if (parsed.bucket !== mediaBucket) return raw;
  const { data, error } = await admin.storage
    .from(parsed.bucket)
    .createSignedUrl(parsed.path, Math.max(60, signedReadTtlSeconds));
  if (error || !data?.signedUrl) return raw;
  return data.signedUrl;
}

async function decorateEntryPhotos(
  admin: ReturnType<typeof createServiceRoleClient>,
  entry: DiaryEntryRow,
): Promise<DecoratedDiaryEntryRow> {
  const daily = await Promise.all((entry.photo_daily_urls ?? []).map((v) => toRenderableUrl(admin, v)));
  const food = await Promise.all((entry.photo_food_urls ?? []).map((v) => toRenderableUrl(admin, v)));
  const outfit = await Promise.all((entry.photo_outfit_urls ?? []).map((v) => toRenderableUrl(admin, v)));
  return {
    ...entry,
    photo_daily_urls: daily,
    photo_food_urls: food,
    photo_outfit_urls: outfit,
  };
}

export async function GET(
  request: Request,
  context: { params: Promise<{ pairId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await context.params;
  const viewerUserId = auth.ctx.user.id;
  const { searchParams } = new URL(request.url);
  const date = (searchParams.get("date") ?? "").trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) {
    return jsonError(400, "date must be in YYYY-MM-DD format");
  }

  const admin = createServiceRoleClient();
  const pair = await getPairForMember(admin, pairId, viewerUserId);
  if (!pair) return jsonError(404, "Pair not found or access denied");

  const partnerUserId = pair.user_a_id === viewerUserId ? pair.user_b_id : pair.user_a_id;

  const { data: rows, error } = await admin
    .from("diary_entries")
    .select("*")
    .eq("pair_id", pairId)
    .eq("entry_date", date);
  if (error) return jsonError(500, error.message);

  const entries = (rows ?? []) as DiaryEntryRow[];
  const viewerEntryRaw = entries.find((e) => e.author_user_id === viewerUserId) ?? null;
  const partnerEntryRaw = entries.find((e) => e.author_user_id === partnerUserId) ?? null;

  const { data: playlist, error: playlistErr } = await admin
    .from("pair_spotify_playlists")
    .select("spotify_playlist_id")
    .eq("pair_id", pairId)
    .maybeSingle();
  if (playlistErr) return jsonError(500, playlistErr.message);

  const { data: timelineRows, error: timelineErr } = await admin
    .from("diary_entries")
    .select("entry_date, author_user_id, submitted_at")
    .eq("pair_id", pairId);
  if (timelineErr) return jsonError(500, timelineErr.message);

  const { data: profileSettings, error: profileErr } = await admin
    .from("profile_settings")
    .select("iana_timezone")
    .eq("user_id", viewerUserId)
    .maybeSingle();
  if (profileErr) return jsonError(500, profileErr.message);

  const viewerIanaTimezone =
    typeof profileSettings?.iana_timezone === "string" && profileSettings.iana_timezone.length > 0
      ? profileSettings.iana_timezone
      : "UTC";

  const segments = buildDiaryTimeline({
    pairCreatedAt: pair.created_at,
    userAId: pair.user_a_id,
    userBId: pair.user_b_id,
    viewerUserId,
    viewerIanaTimezone: viewerIanaTimezone,
    entries: (timelineRows ?? []) as {
      entry_date: string;
      author_user_id: string;
      submitted_at: string;
    }[],
  });

  const day = segments.find((s) => s.kind === "day" && s.date === date);
  const canOpen = day?.kind === "day" ? day.can_open : Boolean(viewerEntryRaw);
  const canViewPartner = day?.kind === "day" ? day.can_view_partner_content : false;
  const lockReason = day?.kind === "day" ? day.lock_reason : "missing_own_entry";
  const countdownSeconds = day?.kind === "day" ? day.countdown_seconds : null;

  const viewerEntry = viewerEntryRaw ? await decorateEntryPhotos(admin, viewerEntryRaw) : null;
  const partnerEntry =
    canViewPartner && partnerEntryRaw ? await decorateEntryPhotos(admin, partnerEntryRaw) : null;

  return jsonOk({
    date,
    can_open: canOpen,
    can_view_partner_content: canViewPartner,
    lock_reason: lockReason,
    countdown_seconds: countdownSeconds,
    viewer_user_id: viewerUserId,
    partner_user_id: partnerUserId,
    spotify_playlist_id: playlist?.spotify_playlist_id ?? null,
    viewer_entry: viewerEntry,
    partner_entry: partnerEntry,
  });
}
