import { exchangeAuthorizationCodeForAdminTokens } from "@/lib/spotify/service";
import { jsonError } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

/**
 * Spotify OAuth redirect target (Authorization Code). Register the same URL in the Spotify Dashboard.
 * After visiting `/authorize`, Spotify redirects here with `?code=`; tokens are stored in `spotify_admin`.
 */
export async function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const err = searchParams.get("error");
  if (err) {
    const desc = searchParams.get("error_description") ?? err;
    return jsonError(400, desc);
  }

  const code = searchParams.get("code")?.trim();
  if (!code) return jsonError(400, "Missing code query parameter");

  try {
    await exchangeAuthorizationCodeForAdminTokens(code);
  } catch (e) {
    const msg = e instanceof Error ? e.message : "Token exchange failed";
    return jsonError(502, msg);
  }

  return new Response(
    "Spotify admin tokens saved. You can close this tab.",
    {
      status: 200,
      headers: { "Content-Type": "text/plain; charset=utf-8" },
    },
  );
}
