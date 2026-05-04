import { getPairForMember } from "@/lib/api/pair-access";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type PatchBody = {
  reveal_timing?: string;
  default_timezone?: string;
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
    .from("diary_settings")
    .select("*")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (error) return jsonError(500, error.message);
  return jsonOk({ diary_settings: data });
}

export async function PATCH(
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

  let body: PatchBody;
  try {
    body = (await request.json()) as PatchBody;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const updates: Record<string, unknown> = {};
  if (body.reveal_timing !== undefined)
    updates.reveal_timing = body.reveal_timing;
  if (body.default_timezone !== undefined)
    updates.default_timezone = body.default_timezone;

  if (Object.keys(updates).length === 0) {
    return jsonError(400, "No fields to update");
  }

  updates.updated_at = new Date().toISOString();

  const { data, error } = await auth.ctx.supabase
    .from("diary_settings")
    .update(updates)
    .eq("pair_id", pairId)
    .select()
    .maybeSingle();

  if (error) return jsonError(500, error.message);
  return jsonOk({ diary_settings: data });
}
