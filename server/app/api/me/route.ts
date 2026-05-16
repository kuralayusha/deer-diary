import { loadActivePairBundle } from "@/lib/api/active-pair-context";
import { createServiceRoleClient } from "@/lib/supabase/admin";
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

  let active_pair: unknown = null;
  try {
    const admin = createServiceRoleClient();
    const bundle = await loadActivePairBundle(admin, userId);
    if (bundle) {
      const ds = bundle.diary_settings;
      const milestonesDone = Boolean(ds?.owner_milestones_completed_at);
      const prefsDone = Boolean(ds?.owner_diary_prefs_completed_at);
      active_pair = {
        id: bundle.pair.id,
        user_a_id: bundle.pair.user_a_id,
        user_b_id: bundle.pair.user_b_id,
        inviter_user_id: bundle.pair.inviter_user_id,
        created_at: bundle.pair.created_at,
        is_owner: bundle.pair.inviter_user_id === userId,
        display_name_a: bundle.display_name_a,
        display_name_b: bundle.display_name_b,
        relationship_start_on: bundle.relationship_start_on,
        spotify_playlist_name: bundle.spotify_playlist_name,
        diary_settings: ds,
        pair_setup_complete: milestonesDone && prefsDone,
        owner_milestones_completed: milestonesDone,
        owner_diary_prefs_completed: prefsDone,
      };
    }
  } catch (e) {
    const msg = e instanceof Error ? e.message : "active_pair load failed";
    return jsonError(500, msg);
  }

  return jsonOk(
    {
      user: { id: user.id, email: user.email },
      profile: profile ?? null,
      profile_settings: settings ?? null,
      active_pair,
    },
    {
      headers: {
        "Cache-Control": "private, no-store, max-age=0, must-revalidate",
      },
    },
  );
}
