import { getPairForMember } from "@/lib/api/pair-access";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const ALLOWED_TYPES = new Set([
  "relationship_start",
  "first_date",
  "first_kiss",
  "custom",
]);

type PatchBody = {
  milestone_type?: string;
  occurred_on?: string;
  title?: string | null;
};

export async function PATCH(
  request: Request,
  context: { params: Promise<{ pairId: string; milestoneId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId, milestoneId } = await context.params;
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  let body: PatchBody;
  try {
    body = (await request.json()) as PatchBody;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const updates: Record<string, unknown> = {};
  if (body.milestone_type !== undefined) {
    const milestoneType = body.milestone_type.trim();
    if (!ALLOWED_TYPES.has(milestoneType)) {
      return jsonError(400, `Invalid milestone_type: ${milestoneType}`);
    }
    updates.milestone_type = milestoneType;
  }
  if (body.occurred_on !== undefined) updates.occurred_on = body.occurred_on;
  if (body.title !== undefined) updates.title = body.title;

  if (Object.keys(updates).length === 0) {
    return jsonError(400, "No fields to update");
  }

  const { data, error } = await auth.ctx.supabase
    .from("pair_milestones")
    .update(updates)
    .eq("id", milestoneId)
    .eq("pair_id", pairId)
    .select()
    .maybeSingle();

  if (error) return jsonError(500, error.message);
  if (!data) return jsonError(404, "Milestone not found");
  return jsonOk({ pair_milestone: data });
}

export async function DELETE(
  request: Request,
  context: { params: Promise<{ pairId: string; milestoneId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId, milestoneId } = await context.params;
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  const { data, error } = await auth.ctx.supabase
    .from("pair_milestones")
    .delete()
    .eq("id", milestoneId)
    .eq("pair_id", pairId)
    .select("id");

  if (error) return jsonError(500, error.message);
  if (!data?.length) return jsonError(404, "Milestone not found");
  return new Response(null, { status: 204 });
}
