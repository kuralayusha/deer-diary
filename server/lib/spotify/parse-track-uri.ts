/**
 * Normalize user-provided Spotify track URL or URI to `spotify:track:{id}`.
 */
export function resolveSpotifyTrackUri(input: string | null | undefined): string | null {
  if (input == null) return null;
  const t = input.trim();
  if (!t) return null;
  if (t.startsWith("spotify:track:")) return t;
  const open = t.match(
    /open\.spotify\.com\/(?:intl-[a-z]{2}\/)?track\/([a-zA-Z0-9]+)/,
  );
  if (open?.[1]) return `spotify:track:${open[1]}`;
  return null;
}

export function spotifyTrackIdFromUri(uri: string): string | null {
  const m = uri.match(/^spotify:track:([a-zA-Z0-9]+)$/);
  return m?.[1] ?? null;
}
