import { ensureProfileAndSettings } from "@/lib/api/bootstrap-profile";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function POST(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  try {
    const result = await ensureProfileAndSettings(
      auth.ctx.supabase,
      auth.ctx.user,
    );
    return jsonOk({
      success: true,
      profileCreated: result.profileCreated,
      settingsCreated: result.settingsCreated,
    });
  } catch (e) {
    const msg = e instanceof Error ? e.message : "Bootstrap failed";
    return jsonError(500, msg);
  }
}
