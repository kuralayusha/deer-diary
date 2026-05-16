import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const ALLOWED_TYPES = new Set([
  "relationship_start",
  "first_date",
  "first_kiss",
  "custom",
]);

type MilestoneInput = {
  milestone_type: string;
  occurred_on: string;
  title?: string | null;
};

type Body = { milestones: MilestoneInput[] };

export async function POST(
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
    return jsonError(403, "Only the pair owner (inviter) can complete milestones setup");
  }

  let body: Body;
  try {
    body = (await request.json()) as Body;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const milestones = body.milestones;
  if (!Array.isArray(milestones) || milestones.length === 0) {
    return jsonError(400, "milestones must be a non-empty array");
  }

  const { data: dsRow, error: dsErr } = await admin
    .from("diary_settings")
    .select("owner_milestones_completed_at")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (dsErr) return jsonError(500, dsErr.message);
  if (!dsRow) return jsonError(404, "diary_settings missing for pair");

  const setupAlreadyCompleted = Boolean(dsRow.owner_milestones_completed_at);

  const types = new Set<string>();
  for (const m of milestones) {
    if (!m || typeof m.milestone_type !== "string" || typeof m.occurred_on !== "string") {
      return jsonError(400, "Each milestone needs milestone_type and occurred_on (ISO date)");
    }
    if (!ALLOWED_TYPES.has(m.milestone_type)) {
      return jsonError(400, `Invalid milestone_type: ${m.milestone_type}`);
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(m.occurred_on.slice(0, 10))) {
      return jsonError(400, "occurred_on must be a YYYY-MM-DD date");
    }
    types.add(m.milestone_type);
  }

  if (!setupAlreadyCompleted && !types.has("relationship_start")) {
    return jsonError(400, "relationship_start milestone is required");
  }

  const rows = milestones.map((m) => ({
    pair_id: pairId,
    milestone_type: m.milestone_type,
    occurred_on: m.occurred_on.slice(0, 10),
    title: m.title?.trim() ? m.title.trim() : null,
  }));

  if (setupAlreadyCompleted) {
    // Settings / re-save: only replace the milestone types sent in the body.
    for (const type of types) {
      const { error: delTypeErr } = await admin
        .from("pair_milestones")
        .delete()
        .eq("pair_id", pairId)
        .eq("milestone_type", type);
      if (delTypeErr) return jsonError(500, delTypeErr.message);
    }

    const { error: insErr } = await admin.from("pair_milestones").insert(rows);
    if (insErr) return jsonError(500, insErr.message);

    const { error: touchErr } = await admin
      .from("diary_settings")
      .update({ updated_at: new Date().toISOString() })
      .eq("pair_id", pairId);
    if (touchErr) return jsonError(500, touchErr.message);

    return jsonOk({ ok: true, updated: true });
  }

  const { error: delErr } = await admin.from("pair_milestones").delete().eq("pair_id", pairId);
  if (delErr) return jsonError(500, delErr.message);

  const { error: insErr } = await admin.from("pair_milestones").insert(rows);
  if (insErr) return jsonError(500, insErr.message);

  const { error: updErr } = await admin
    .from("diary_settings")
    .update({ owner_milestones_completed_at: new Date().toISOString(), updated_at: new Date().toISOString() })
    .eq("pair_id", pairId);

  if (updErr) return jsonError(500, updErr.message);

  return jsonOk({ ok: true });
}
