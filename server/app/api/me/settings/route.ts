import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type PatchBody = {
  display_name?: string;
  avatar_url?: string | null;
  language?: string;
  iana_timezone?: string;
  /** ISO 8601; set when onboarding finished */
  onboarding_completed_at?: string | null;
};

export async function PATCH(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  let body: PatchBody;
  try {
    body = (await request.json()) as PatchBody;
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const updates: Record<string, unknown> = {};
  if (body.display_name !== undefined)
    updates.display_name = body.display_name;
  if (body.avatar_url !== undefined) updates.avatar_url = body.avatar_url;
  if (body.language !== undefined) updates.language = body.language;
  if (body.iana_timezone !== undefined)
    updates.iana_timezone = body.iana_timezone;
  if (body.onboarding_completed_at !== undefined) {
    updates.onboarding_completed_at = body.onboarding_completed_at;
  }

  if (Object.keys(updates).length === 0) {
    return jsonError(400, "No fields to update");
  }

  updates.updated_at = new Date().toISOString();

  const { data, error } = await auth.ctx.supabase
    .from("profile_settings")
    .update(updates)
    .eq("user_id", auth.ctx.user.id)
    .select()
    .maybeSingle();

  if (error) return jsonError(500, error.message);
  if (!data) {
    return jsonError(
      404,
      "profile_settings row missing; call POST /api/me/bootstrap first",
    );
  }

  return jsonOk({ profile_settings: data });
}
