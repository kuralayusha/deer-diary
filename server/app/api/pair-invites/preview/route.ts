import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const url = new URL(request.url);
  const code = url.searchParams.get("code")?.trim();
  if (!code) return jsonError(400, "code query parameter is required");

  const admin = createServiceRoleClient();
  const uid = auth.ctx.user.id;

  const { data: invite, error: invErr } = await admin
    .from("pair_invites")
    .select("id, invite_code, status, inviter_user_id, expires_at")
    .eq("invite_code", code)
    .maybeSingle();

  if (invErr) return jsonError(500, invErr.message);

  if (!invite || invite.status !== "pending") {
    return jsonOk({
      valid: false,
      inviter_display_name: null as string | null,
      invite_status: invite?.status ?? null,
      invitee_has_active_pair: false,
    });
  }

  if (invite.expires_at) {
    const exp = new Date(invite.expires_at as string);
    if (exp.getTime() < Date.now()) {
      return jsonOk({
        valid: false,
        inviter_display_name: null as string | null,
        invite_status: "expired",
        invitee_has_active_pair: false,
      });
    }
  }

  const inviterId = invite.inviter_user_id as string;
  if (inviterId === uid) {
    return jsonOk({
      valid: false,
      inviter_display_name: null as string | null,
      invite_status: invite.status,
      invitee_has_active_pair: false,
    });
  }

  const { data: inviterSettings, error: nameErr } = await admin
    .from("profile_settings")
    .select("display_name")
    .eq("user_id", inviterId)
    .maybeSingle();

  if (nameErr) return jsonError(500, nameErr.message);

  const { data: activePairs, error: pairErr } = await admin
    .from("pairs")
    .select("id")
    .eq("status", "active")
    .or(`user_a_id.eq.${uid},user_b_id.eq.${uid}`)
    .limit(1);

  if (pairErr) return jsonError(500, pairErr.message);
  const inviteeHasActivePair = Boolean(activePairs && activePairs.length > 0);

  return jsonOk({
    valid: true,
    inviter_display_name: (inviterSettings?.display_name as string) ?? "Someone",
    invite_status: invite.status,
    invitee_has_active_pair: inviteeHasActivePair,
  });
}
