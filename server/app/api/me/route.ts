import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { user, supabase } = auth.ctx;
  const userId = user.id;

  const { data: profile, error: pErr } = await supabase
    .from("profiles")
    .select("*")
    .eq("id", userId)
    .maybeSingle();

  if (pErr) return jsonError(500, pErr.message);

  const { data: settings, error: sErr } = await supabase
    .from("profile_settings")
    .select("*")
    .eq("user_id", userId)
    .maybeSingle();

  if (sErr) return jsonError(500, sErr.message);

  return jsonOk({
    user: { id: user.id, email: user.email },
    profile: profile ?? null,
    profile_settings: settings ?? null,
  });
}
