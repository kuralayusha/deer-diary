import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const REVEAL_TIMING = new Set(["instant", "after_1_week", "after_1_year"]);

type Body = {
  default_timezone?: string;
  reveal_timing?: string;
  reveal_delay_days?: number | null;
  complete_prefs?: boolean;
};

export async function PATCH(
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

  if (pair.inviter_user_id !== uid) {
    return jsonError(403, "Only the pair owner (inviter) can update diary settings setup");
  }

  let body: Body;
  try {
    body = (await request.json()) as Body;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const { data: ds, error: dsErr } = await admin
    .from("diary_settings")
    .select("*")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (dsErr) return jsonError(500, dsErr.message);
  if (!ds) return jsonError(404, "diary_settings missing for pair");

  if (!ds.owner_milestones_completed_at) {
    return jsonError(428, "Complete milestones setup first");
  }

  const patch: Record<string, unknown> = {
    updated_at: new Date().toISOString(),
  };

  if (body.default_timezone !== undefined) {
    if (typeof body.default_timezone !== "string" || !body.default_timezone.trim()) {
      return jsonError(400, "default_timezone must be a non-empty string");
    }
    patch.default_timezone = body.default_timezone.trim();
  }

  if (body.reveal_timing !== undefined) {
    if (typeof body.reveal_timing !== "string" || !REVEAL_TIMING.has(body.reveal_timing)) {
      return jsonError(400, "reveal_timing must be instant | after_1_week | after_1_year");
    }
    patch.reveal_timing = body.reveal_timing;
  }

  if (body.reveal_delay_days !== undefined) {
    if (body.reveal_delay_days !== null && (typeof body.reveal_delay_days !== "number" || body.reveal_delay_days < 0)) {
      return jsonError(400, "reveal_delay_days must be null or a non-negative integer");
    }
    patch.reveal_delay_days = body.reveal_delay_days;
  }

  if (body.complete_prefs === true) {
    if (ds.owner_diary_prefs_completed_at) {
      return jsonError(409, "Diary preferences setup already completed");
    }
    patch.owner_diary_prefs_completed_at = new Date().toISOString();
  }

  const { data: updated, error: updErr } = await admin
    .from("diary_settings")
    .update(patch)
    .eq("pair_id", pairId)
    .select()
    .single();

  if (updErr) return jsonError(500, updErr.message);

  return jsonOk({ diary_settings: updated });
}
