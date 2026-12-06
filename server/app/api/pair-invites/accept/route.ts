import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type Body = {
  invite_code: string;
  /** Required when invitee already has an active pair; deletes old pair (CASCADE diary data). */
  confirm_replace_pair?: boolean;
};

/** Error codes returned by `accept_pair_invite` (sql/23). */
const ERRORS: Record<string, [status: number, message: string]> = {
  profile_missing: [400, "Profile missing; call POST /api/me/bootstrap first"],
  not_found: [404, "Invite not found"],
  own_invite: [400, "Cannot accept your own invite"],
  not_pending: [409, "Invite is no longer pending"],
  expired: [409, "Invite has expired"],
  pair_exists: [409, "Pair already exists between these users"],
  inviter_paired: [409, "Inviter already has an active pair"],
};

export async function POST(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  let body: Body;
  try {
    body = (await request.json()) as Body;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const code = typeof body?.invite_code === "string" ? body.invite_code.trim() : "";
  if (!code) return jsonError(400, "invite_code is required");

  const { data, error } = await createServiceRoleClient().rpc("accept_pair_invite", {
    p_code: code,
    // Always the authenticated user, never a value from the request.
    p_accepter: auth.ctx.user.id,
    p_replace: body.confirm_replace_pair === true,
  });

  if (error) return jsonError(500, error.message);

  if (data.error === "confirmation_required") {
    return jsonError(428, "confirmation_required", {
      code: "confirmation_required",
      invitee_has_active_pair: true,
    });
  }
  if (data.error) {
    const [status, message] = ERRORS[data.error as string] ?? [500, "Could not accept invite"];
    return jsonError(status, message);
  }

  return jsonOk({ pair: data.pair, pair_invite: data.pair_invite });
}
