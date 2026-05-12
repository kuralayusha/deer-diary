import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";
import { getTrackRaw, getTrackRawById } from "@/lib/spotify/service";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { searchParams } = new URL(request.url);
  const id = (searchParams.get("id") ?? "").trim();
  const uri = (searchParams.get("uri") ?? searchParams.get("url") ?? "").trim();
  if (!id && !uri) {
    return jsonError(400, "Spotify track id or uri is required");
  }

  try {
    const track = id ? await getTrackRawById(id) : await getTrackRaw(uri);
    if (!track) return jsonError(404, "Spotify track not found");

    return jsonOk({
      track: {
        id: track.id,
        name: track.name,
        artists: track.artists,
        uri: track.uri,
        preview_url: track.preview_url,
        external_urls: track.external_urls,
        duration_ms: track.duration_ms,
        album: track.album,
      },
    });
  } catch (e) {
    const msg = e instanceof Error ? e.message : "Spotify track lookup failed";
    return jsonError(502, msg);
  }
}
