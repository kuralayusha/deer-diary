/** Server-only Spotify Dashboard credentials (never expose to client). */

export function requireSpotifyClientCredentials(): { clientId: string; clientSecret: string } {
  const clientId = process.env.SPOTIFY_CLIENT_ID;
  const clientSecret = process.env.SPOTIFY_CLIENT_SECRET;
  if (!clientId?.trim() || !clientSecret?.trim()) {
    throw new Error("Missing SPOTIFY_CLIENT_ID or SPOTIFY_CLIENT_SECRET");
  }
  return { clientId: clientId.trim(), clientSecret: clientSecret.trim() };
}

export function getSpotifyRedirectUri(): string | undefined {
  const u = process.env.SPOTIFY_REDIRECT_URI?.trim();
  return u || undefined;
}
