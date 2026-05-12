import { inviteCodeForUserId } from "@/lib/api/invite-code";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const uid = auth.ctx.user.id;
  const { data, error } = await auth.ctx.supabase
    .from("pair_invites")
    .select("*")
    .or(`inviter_user_id.eq.${uid},accepted_by_user_id.eq.${uid}`)
    .order("created_at", { ascending: false });

  if (error) return jsonError(500, error.message);
  return jsonOk({ pair_invites: data ?? [] });
}

type PostBody = {
  expires_in_days?: number;
};

export async function POST(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  let body: PostBody = {};
  try {
    const text = await request.text();
    if (text) body = JSON.parse(text) as PostBody;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const inviter = auth.ctx.user.id;
  const admin = createServiceRoleClient();
  const { data: profile } = await auth.ctx.supabase
    .from("profiles")
    .select("id")
    .eq("id", inviter)
    .maybeSingle();

  if (!profile) {
    return jsonError(
      400,
      "Profile missing; call POST /api/me/bootstrap first",
    );
  }

  const { data: activePairs, error: activeErr } = await admin
    .from("pairs")
    .select("id")
    .eq("status", "active")
    .or(`user_a_id.eq.${inviter},user_b_id.eq.${inviter}`)
    .limit(1);

  if (activeErr) return jsonError(500, activeErr.message);
  if ((activePairs ?? []).length > 0) {
    return jsonError(409, "User already has an active pair");
  }

  let expiresAt: string | null = null;
  if (typeof body.expires_in_days === "number" && body.expires_in_days > 0) {
    const d = new Date();
    d.setDate(d.getDate() + body.expires_in_days);
    expiresAt = d.toISOString();
  }

  const nowMs = Date.now();
  const { data: inviteRows, error: pendErr } = await admin
    .from("pair_invites")
    .select("*")
    .eq("inviter_user_id", inviter)
    .order("created_at", { ascending: false });

  if (pendErr) return jsonError(500, pendErr.message);

  const reusable = (inviteRows ?? []).find((row) => {
    if (row.status !== "pending") return false;
    const exp = row.expires_at as string | null | undefined;
    return !exp || new Date(exp).getTime() > nowMs;
  });

  if (reusable) {
    return jsonOk({ pair_invite: reusable });
  }

  const code = inviteCodeForUserId(inviter);
  const latest = inviteRows?.[0];

  if (latest) {
    const { data, error } = await admin
      .from("pair_invites")
      .update({
        invite_code: code,
        status: "pending",
        accepted_by_user_id: null,
        expires_at: expiresAt,
      })
      .eq("id", latest.id)
      .select()
      .single();

    if (error) return jsonError(500, error.message);
    return jsonOk({ pair_invite: data });
  }

  const { data, error } = await admin
    .from("pair_invites")
    .insert({
      invite_code: code,
      inviter_user_id: inviter,
      status: "pending",
      expires_at: expiresAt,
    })
    .select()
    .single();

  if (error) return jsonError(500, error.message);
  return jsonOk({ pair_invite: data });
}
