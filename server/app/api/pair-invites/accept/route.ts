import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type Body = {
  invite_code: string;
  /** Required when invitee already has an active pair; deletes old pair (CASCADE diary data). */
  confirm_replace_pair?: boolean;
};

function orderedPairUserIds(a: string, b: string): [string, string] {
  return a < b ? [a, b] : [b, a];
}

export async function POST(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  let body: Body;
  try {
    body = (await request.json()) as Body;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const code = body.invite_code?.trim();
  if (!code) return jsonError(400, "invite_code is required");

  const accepterId = auth.ctx.user.id;
  const { supabase } = auth.ctx;
  const admin = createServiceRoleClient();

  const { data: accepterProfile } = await supabase
    .from("profiles")
    .select("id")
    .eq("id", accepterId)
    .maybeSingle();

  if (!accepterProfile) {
    return jsonError(
      400,
      "Profile missing; call POST /api/me/bootstrap first",
    );
  }

  const { data: invite, error: invErr } = await admin
    .from("pair_invites")
    .select("*")
    .eq("invite_code", code)
    .maybeSingle();

  if (invErr) return jsonError(500, invErr.message);
  if (!invite) return jsonError(404, "Invite not found");

  if (invite.status !== "pending") {
    return jsonError(409, "Invite is no longer pending");
  }

  if (invite.expires_at) {
    const exp = new Date(invite.expires_at as string);
    if (exp.getTime() < Date.now()) {
      return jsonError(409, "Invite has expired");
    }
  }

  const inviterId = invite.inviter_user_id as string;
  if (inviterId === accepterId) {
    return jsonError(400, "Cannot accept your own invite");
  }

  const [userA, userB] = orderedPairUserIds(inviterId, accepterId);

  const { data: existingPair } = await admin
    .from("pairs")
    .select("id")
    .eq("user_a_id", userA)
    .eq("user_b_id", userB)
    .maybeSingle();

  if (existingPair) {
    return jsonError(409, "Pair already exists between these users");
  }

  const { data: activePairs, error: activeErr } = await admin
    .from("pairs")
    .select("id, user_a_id, user_b_id")
    .eq("status", "active")
    .or(`user_a_id.in.(${inviterId},${accepterId}),user_b_id.in.(${inviterId},${accepterId})`);

  if (activeErr) return jsonError(500, activeErr.message);
  const inviterHasActivePair = Boolean(
    (activePairs ?? []).some((p) => p.user_a_id === inviterId || p.user_b_id === inviterId),
  );
  const inviteeActivePairIds = (activePairs ?? [])
    .filter((p) => p.user_a_id === accepterId || p.user_b_id === accepterId)
    .map((p) => p.id as string)
    .filter(Boolean);
  const hasActivePair = inviteeActivePairIds.length > 0;

  if (inviterHasActivePair) {
    return jsonError(409, "Inviter already has an active pair");
  }

  if (hasActivePair && !body.confirm_replace_pair) {
    return jsonError(428, "confirmation_required", {
      code: "confirmation_required",
      invitee_has_active_pair: true,
    });
  }

  if (hasActivePair && body.confirm_replace_pair) {
    const { error: delErr } = await admin.from("pairs").delete().in("id", inviteeActivePairIds);
    if (delErr) return jsonError(500, delErr.message);
  }

  const { data: pair, error: pairErr } = await admin
    .from("pairs")
    .insert({
      user_a_id: userA,
      user_b_id: userB,
      inviter_user_id: inviterId,
      status: "active",
    })
    .select()
    .single();

  if (pairErr) return jsonError(500, pairErr.message);

  const pairId = pair.id as string;

  const { error: dsErr } = await admin.from("diary_settings").insert({
    pair_id: pairId,
    default_timezone: "UTC",
  });

  if (dsErr) {
    await admin.from("pairs").delete().eq("id", pairId);
    return jsonError(500, dsErr.message);
  }

  const { error: updErr } = await admin
    .from("pair_invites")
    .update({
      status: "accepted",
      accepted_by_user_id: accepterId,
    })
    .eq("id", invite.id);

  if (updErr) return jsonError(500, updErr.message);

  const { error: revokeErr } = await admin
    .from("pair_invites")
    .update({ status: "revoked" })
    .eq("inviter_user_id", accepterId)
    .eq("status", "pending");

  if (revokeErr) return jsonError(500, revokeErr.message);

  return jsonOk({
    pair,
    pair_invite: { ...invite, status: "accepted", accepted_by_user_id: accepterId },
  });
}
