import { requireSpotifyClientCredentials, getSpotifyRedirectUri } from "@/lib/spotify/env";

/**
 * Admin bootstrap token: broad profile + playlist scopes for your own Spotify user.
 * Spotify has no single “all permissions” flag — list every scope you may need.
 * (Playback/streaming scopes are separate products; not required for search + playlists.)
 */
export const SPOTIFY_ADMIN_OAUTH_SCOPES =
  "user-read-email user-read-private playlist-modify-private playlist-modify-public playlist-read-private playlist-read-collaborative";

export function buildSpotifyAdminAuthorizeURL(): string {
  const { clientId } = requireSpotifyClientCredentials();
  const redirectUri = getSpotifyRedirectUri();
  if (!redirectUri) {
    throw new Error("SPOTIFY_REDIRECT_URI is not set");
  }

  const params = new URLSearchParams({
    client_id: clientId,
    response_type: "code",
    redirect_uri: redirectUri,
    scope: SPOTIFY_ADMIN_OAUTH_SCOPES,
    show_dialog: "true",
  });

  return `https://accounts.spotify.com/authorize?${params.toString()}`;
}

export function tryBuildSpotifyAdminAuthorizeURL():
  | { ok: true; url: string }
  | { ok: false; message: string } {
  try {
    return { ok: true, url: buildSpotifyAdminAuthorizeURL() };
  } catch (e) {
    return {
      ok: false,
      message: e instanceof Error ? e.message : String(e),
    };
  }
}
