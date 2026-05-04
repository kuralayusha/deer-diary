import { getPairForMember } from "@/lib/api/pair-access";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(
  _request: Request,
  context: { params: Promise<{ pairId: string }> },
) {
  const auth = await getAuthContext(_request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await context.params;
  const pair = await getPairForMember(
    auth.ctx.supabase,
    pairId,
    auth.ctx.user.id,
  );
  if (!pair) return jsonError(404, "Pair not found or access denied");

  return jsonOk({ pair });
}
