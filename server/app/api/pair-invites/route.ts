import { randomInviteCode } from "@/lib/api/invite-code";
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

  let code = randomInviteCode();
  for (let attempt = 0; attempt < 5; attempt++) {
    const { data: clash } = await auth.ctx.supabase
      .from("pair_invites")
      .select("id")
      .eq("invite_code", code)
      .maybeSingle();
    if (!clash) break;
    code = randomInviteCode();
  }

  let expiresAt: string | null = null;
  if (typeof body.expires_in_days === "number" && body.expires_in_days > 0) {
    const d = new Date();
    d.setDate(d.getDate() + body.expires_in_days);
    expiresAt = d.toISOString();
  }

  const { data, error } = await auth.ctx.supabase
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
