import { buildDiaryTimeline } from "@/lib/api/build-diary-timeline";
import { isOwnMediaPath, mediaBucket } from "@/lib/api/diary-media";
import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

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
  submitted_at: string;
  created_at: string;
  updated_at: string;
};

type DecoratedDiaryEntryRow = DiaryEntryRow & {
  photo_daily_urls: string[];
  photo_food_urls: string[];
  photo_outfit_urls: string[];
};

/** Signs only paths inside the author's own folder; anything else is dropped. */
async function signPhotos(
  admin: ReturnType<typeof createServiceRoleClient>,
  entry: DiaryEntryRow,
  values: string[] | null,
): Promise<string[]> {
  const own = (values ?? []).filter((v) => isOwnMediaPath(v, entry.pair_id, entry.author_user_id));
  const signed = await Promise.all(
    own.map(async (value) => {
      const { data } = await admin.storage
        .from(mediaBucket)
        .createSignedUrl(value.slice(mediaBucket.length + 1), Math.max(60, signedReadTtlSeconds));
      return data?.signedUrl ?? null;
    }),
  );
  return signed.filter((url): url is string => url !== null);
}

async function decorateEntryPhotos(
  admin: ReturnType<typeof createServiceRoleClient>,
  entry: DiaryEntryRow,
): Promise<DiaryEntryRow> {
  const [daily, food, outfit] = await Promise.all([
    signPhotos(admin, entry, entry.photo_daily_urls),
    signPhotos(admin, entry, entry.photo_food_urls),
    signPhotos(admin, entry, entry.photo_outfit_urls),
  ]);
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
    viewer_entry: viewerEntry,
    partner_entry: partnerEntry,
  });
}
