import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";
import { searchTracksRaw } from "@/lib/spotify/service";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { searchParams } = new URL(request.url);
  const q = (searchParams.get("q") ?? "").trim();
  if (q.length < 3) {
    return jsonError(400, "Query must be at least 3 characters");
  }

  try {
    const tracks = await searchTracksRaw(q);
    return jsonOk({
      tracks: tracks.map((t) => ({
        id: t.id,
        name: t.name,
        artists: t.artists,
        uri: t.uri,
        preview_url: t.preview_url,
        external_urls: t.external_urls,
        duration_ms: t.duration_ms,
        album: t.album,
      })),
    });
  } catch (e) {
    const msg = e instanceof Error ? e.message : "Spotify search failed";
    return jsonError(502, msg);
  }
}
