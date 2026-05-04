import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const uid = auth.ctx.user.id;
  const { searchParams } = new URL(request.url);
  const status = searchParams.get("status") ?? "active";

  let q = auth.ctx.supabase
    .from("pairs")
    .select("*")
    .or(`user_a_id.eq.${uid},user_b_id.eq.${uid}`);

  if (status === "all") {
    // no filter
  } else {
    q = q.eq("status", status);
  }

  const { data, error } = await q.order("created_at", { ascending: false });

  if (error) return jsonError(500, error.message);
  return jsonOk({ pairs: data ?? [] });
}
