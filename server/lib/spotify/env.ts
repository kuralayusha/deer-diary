/** Server-only Spotify Dashboard credentials (never expose to client). */

export function requireSpotifyClientCredentials(): { clientId: string; clientSecret: string } {
  const clientId = process.env.SPOTIFY_CLIENT_ID;
  const clientSecret = process.env.SPOTIFY_CLIENT_SECRET;
  if (!clientId?.trim() || !clientSecret?.trim()) {
    throw new Error("Missing SPOTIFY_CLIENT_ID or SPOTIFY_CLIENT_SECRET");
  }
  return { clientId: clientId.trim(), clientSecret: clientSecret.trim() };
}

/** Safe for setup UI (does not expose client secret). */
export function tryGetSpotifyClientId(): string | null {
  const clientId = process.env.SPOTIFY_CLIENT_ID?.trim();
  const clientSecret = process.env.SPOTIFY_CLIENT_SECRET?.trim();
  if (!clientId || !clientSecret) return null;
  return clientId;
}

export function getSpotifyRedirectUri(): string | undefined {
  const u = process.env.SPOTIFY_REDIRECT_URI?.trim();
  return u || undefined;
}

/** Gate for `/admin/spotify-admin-connection` — set in Vercel / `.env.local`. */
export function getSpotifyAdminSetupSecret(): string | undefined {
  const u = process.env.SPOTIFY_ADMIN_SETUP_SECRET?.trim();
  return u || undefined;
}
