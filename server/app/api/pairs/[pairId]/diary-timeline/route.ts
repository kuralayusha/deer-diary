import { buildDiaryTimeline } from "@/lib/api/build-diary-timeline";
import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(
  request: Request,
  ctx: { params: Promise<{ pairId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await ctx.params;
  const uid = auth.ctx.user.id;
  const admin = createServiceRoleClient();

  const pair = await getPairForMember(admin, pairId, uid);
  if (!pair) return jsonError(404, "Pair not found");

  const { data: ds, error: dsErr } = await admin
    .from("diary_settings")
    .select("*")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (dsErr) return jsonError(500, dsErr.message);
  if (!ds) return jsonError(404, "diary_settings missing for pair");

  if (!ds.owner_milestones_completed_at || !ds.owner_diary_prefs_completed_at) {
    return jsonError(428, "Pair setup not complete");
  }

  const { data: entries, error: eErr } = await admin
    .from("diary_entries")
    .select("entry_date, author_user_id, submitted_at")
    .eq("pair_id", pairId);

  if (eErr) return jsonError(500, eErr.message);

  const revealDelay =
    typeof ds.reveal_delay_days === "number" && ds.reveal_delay_days > 0
      ? ds.reveal_delay_days
      : 0;

  const { data: profileSettings, error: profileErr } = await admin
    .from("profile_settings")
    .select("iana_timezone")
    .eq("user_id", uid)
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
    viewerUserId: uid,
    viewerIanaTimezone: viewerIanaTimezone,
    entries: (entries ?? []) as {
      entry_date: string;
      author_user_id: string;
      submitted_at: string;
    }[],
    revealDelayDays: revealDelay,
  });

  return jsonOk({
    segments,
    viewer_user_id: uid,
    user_a_id: pair.user_a_id,
    user_b_id: pair.user_b_id,
    viewer_iana_timezone: viewerIanaTimezone,
  });
}
