import type { User } from "@supabase/supabase-js";
import type { SupabaseClient } from "@supabase/supabase-js";

function inferPrimaryProvider(user: User): string {
  const ids = user.identities ?? [];
  if (ids.some((i) => i.provider === "google")) return "google";
  if (ids.some((i) => i.provider === "apple")) return "apple";
  return "email";
}

function avatarUrlFromUser(user: User): string | null {
  const meta = user.user_metadata as Record<string, unknown> | undefined;
  const fromMeta =
    (typeof meta?.avatar_url === "string" && meta.avatar_url) ||
    (typeof meta?.picture === "string" && meta.picture);
  if (typeof fromMeta === "string" && fromMeta.length > 0) return fromMeta;
  const google = idsFind(user, "google");
  const data = google?.identity_data as Record<string, unknown> | undefined;
  const fromId =
    (typeof data?.picture === "string" && data.picture) ||
    (typeof data?.avatar_url === "string" && data.avatar_url);
  return typeof fromId === "string" && fromId.length > 0 ? fromId : null;
}

function idsFind(user: User, provider: string) {
  return user.identities?.find((i) => i.provider === provider);
}

function defaultDisplayName(user: User): string {
  const meta = user.user_metadata as Record<string, unknown> | undefined;
  const fromMeta =
    (typeof meta?.full_name === "string" && meta.full_name) ||
    (typeof meta?.name === "string" && meta.name);
  if (fromMeta) return fromMeta;
  const email = user.email;
  if (email && email.includes("@")) return email.split("@")[0] ?? "Member";
  return "Member";
}

/**
 * Creates `profiles` and `profile_settings` if missing (idempotent; DB trigger
 * `sql/16_trigger_handle_new_user.sql` should create these on signup — this API
 * covers older accounts or clients that never hit the trigger).
 */
export async function ensureProfileAndSettings(
  supabase: SupabaseClient,
  user: User,
): Promise<{ profileCreated: boolean; settingsCreated: boolean }> {
  const userId = user.id;
  const email = user.email ?? "";
  const emailVerified = Boolean(user.email_confirmed_at);
  const primary = inferPrimaryProvider(user);
  const displayName = defaultDisplayName(user);
  const avatarUrl = avatarUrlFromUser(user);

  const { data: existingProfile } = await supabase
    .from("profiles")
    .select("id")
    .eq("id", userId)
    .maybeSingle();

  let profileCreated = false;
  if (!existingProfile) {
    const { error } = await supabase.from("profiles").insert({
      id: userId,
      email,
      email_verified: emailVerified,
      primary_auth_provider: primary,
    });
    if (error) throw new Error(error.message);
    profileCreated = true;
  }

  const { data: existingSettings } = await supabase
    .from("profile_settings")
    .select("user_id")
    .eq("user_id", userId)
    .maybeSingle();

  let settingsCreated = false;
  if (!existingSettings) {
    const { error } = await supabase.from("profile_settings").insert({
      user_id: userId,
      display_name: displayName,
      language: "en",
      iana_timezone: "UTC",
      ...(avatarUrl ? { avatar_url: avatarUrl } : {}),
    });
    if (error) throw new Error(error.message);
    settingsCreated = true;
  }

  return { profileCreated, settingsCreated };
}
