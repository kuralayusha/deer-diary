import { getPairForMember } from "@/lib/api/pair-access";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const ALLOWED_TYPES = new Set([
  "relationship_start",
  "first_date",
  "first_kiss",
  "custom",
]);

type CreateBody = {
  milestone_type: string;
  occurred_on: string;
  title?: string | null;
};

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

  const { data, error } = await auth.ctx.supabase
    .from("pair_milestones")
    .select("*")
    .eq("pair_id", pairId)
    .order("occurred_on", { ascending: false });

  if (error) return jsonError(500, error.message);
  return jsonOk({ pair_milestones: data ?? [] });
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

  if (!body.milestone_type?.trim()) {
    return jsonError(400, "milestone_type is required");
  }
  const milestoneType = body.milestone_type.trim();
  if (!ALLOWED_TYPES.has(milestoneType)) {
    return jsonError(400, `Invalid milestone_type: ${milestoneType}`);
  }
  if (!body.occurred_on) return jsonError(400, "occurred_on is required");

  const { data, error } = await auth.ctx.supabase
    .from("pair_milestones")
    .insert({
      pair_id: pairId,
      milestone_type: milestoneType,
      occurred_on: body.occurred_on,
      title: body.title ?? null,
    })
    .select()
    .single();

  if (error) return jsonError(500, error.message);
  return jsonOk({ pair_milestone: data }, { status: 201 });
}
