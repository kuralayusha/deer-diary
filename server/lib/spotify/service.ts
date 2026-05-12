import type { SupabaseClient } from "@supabase/supabase-js";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { requireSpotifyClientCredentials, getSpotifyRedirectUri } from "@/lib/spotify/env";
import { resolveSpotifyTrackUri, spotifyTrackIdFromUri } from "@/lib/spotify/parse-track-uri";

const ACCOUNTS = "https://accounts.spotify.com";
const API = "https://api.spotify.com/v1";

export type SpotifyAlbumImageJson = {
  url: string;
  height: number | null;
  width: number | null;
};

export type SpotifySearchTrackJson = {
  id: string;
  name: string;
  artists: { name: string }[];
  uri: string;
  preview_url: string | null;
  external_urls: { spotify?: string };
  duration_ms: number;
  album: { name: string; images: SpotifyAlbumImageJson[] };
};

type SpotifyAdminRow = {
  id: number;
  access_token: string | null;
  refresh_token: string | null;
  expires_at: string | null;
  scope: string | null;
  token_type: string | null;
  spotify_user_id: string | null;
  updated_at: string;
};

function basicAuthHeader(clientId: string, clientSecret: string): string {
  const raw = `${clientId}:${clientSecret}`;
  const b64 = Buffer.from(raw, "utf8").toString("base64");
  return `Basic ${b64}`;
}

async function readAdminRow(admin: SupabaseClient): Promise<SpotifyAdminRow | null> {
  const { data, error } = await admin.from("spotify_admin").select("*").eq("id", 1).maybeSingle();
  if (error) throw new Error(error.message);
  return data as SpotifyAdminRow | null;
}

type AdminTokenPatch = Partial<
  Pick<
    SpotifyAdminRow,
    "access_token" | "refresh_token" | "expires_at" | "scope" | "token_type" | "spotify_user_id"
  >
>;

async function updateAdminRow(admin: SupabaseClient, patch: AdminTokenPatch) {
  const { error } = await admin
    .from("spotify_admin")
    .update({
      ...patch,
      updated_at: new Date().toISOString(),
    })
    .eq("id", 1);
  if (error) throw new Error(error.message);
}

export async function getValidAccessToken(admin: SupabaseClient): Promise<string> {
  const { clientId, clientSecret } = requireSpotifyClientCredentials();
  const row = await readAdminRow(admin);
  if (!row?.refresh_token?.trim()) {
    throw new Error("Spotify admin refresh token missing — complete OAuth bootstrap (see .env.example).");
  }

  const skewMs = 60_000;
  const expiresAt = row.expires_at ? Date.parse(row.expires_at) : 0;
  if (
    row.access_token?.trim()
    && expiresAt > Date.now() + skewMs
  ) {
    return row.access_token.trim();
  }

  const body = new URLSearchParams({
    grant_type: "refresh_token",
    refresh_token: row.refresh_token.trim(),
  });

  const res = await fetch(`${ACCOUNTS}/api/token`, {
    method: "POST",
    headers: {
      Authorization: basicAuthHeader(clientId, clientSecret),
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body,
  });

  const json = (await res.json()) as Record<string, unknown>;
  if (!res.ok) {
    throw new Error(
      typeof json.error_description === "string"
        ? json.error_description
        : `Spotify token refresh failed (${res.status})`,
    );
  }

  const accessToken = json.access_token as string | undefined;
  const expiresIn = typeof json.expires_in === "number" ? json.expires_in : 3600;
  const scope = typeof json.scope === "string" ? json.scope : row.scope;
  const tokenType = typeof json.token_type === "string" ? json.token_type : "Bearer";
  const newRefresh =
    typeof json.refresh_token === "string" ? json.refresh_token : row.refresh_token;

  if (!accessToken) throw new Error("Spotify refresh response missing access_token");

  const expiresAtIso = new Date(Date.now() + expiresIn * 1000).toISOString();

  await updateAdminRow(admin, {
    access_token: accessToken,
    refresh_token: newRefresh?.trim() ?? row.refresh_token,
    expires_at: expiresAtIso,
    scope,
    token_type: tokenType,
  });

  return accessToken;
}

async function spotifyFetchJson<T>(
  accessToken: string,
  path: string,
  init?: RequestInit,
): Promise<T> {
  const res = await fetch(`${API}${path}`, {
    ...init,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      ...(init?.headers ?? {}),
    },
  });
  const json = (await res.json()) as T & Record<string, unknown>;
  if (!res.ok) {
    const errJson = json as unknown as { error?: { message?: string } };
    const msg =
      typeof errJson.error?.message === "string"
        ? errJson.error.message
        : `Spotify API error (${res.status})`;
    throw new Error(msg);
  }
  return json;
}

function mapTrackAlbumImages(item: Record<string, unknown>): SpotifyAlbumImageJson[] {
  const raw = item.album;
  if (!raw || typeof raw !== "object") return [];
  const album = raw as { images?: unknown };
  if (!Array.isArray(album.images)) return [];
  return album.images
    .filter((im): im is Record<string, unknown> => im !== null && typeof im === "object")
    .map((im) => ({
      url: typeof im.url === "string" ? im.url : "",
      height: typeof im.height === "number" ? im.height : null,
      width: typeof im.width === "number" ? im.width : null,
    }))
    .filter((im) => im.url.length > 0);
}

function mapTrackAlbumName(item: Record<string, unknown>): string {
  const raw = item.album;
  if (!raw || typeof raw !== "object") return "";
  const name = (raw as { name?: unknown }).name;
  return typeof name === "string" ? name : "";
}

export async function searchTracksRaw(
  query: string,
): Promise<SpotifySearchTrackJson[]> {
  const admin = createServiceRoleClient();
  const token = await getValidAccessToken(admin);
  const q = encodeURIComponent(query.trim());
  const data = await spotifyFetchJson<{
    tracks?: { items?: Record<string, unknown>[] };
  }>(token, `/search?q=${q}&type=track&limit=20`);

  const items = data.tracks?.items ?? [];
  return items.map((item) => ({
    id: String(item.id ?? ""),
    name: String(item.name ?? ""),
    artists: Array.isArray(item.artists)
      ? (item.artists as { name?: string }[]).map((a) => ({
          name: String(a.name ?? ""),
        }))
      : [],
    uri: String(item.uri ?? ""),
    preview_url:
      item.preview_url === null || typeof item.preview_url === "string"
        ? item.preview_url
        : null,
    external_urls:
      item.external_urls && typeof item.external_urls === "object"
        ? (item.external_urls as { spotify?: string })
        : {},
    duration_ms: typeof item.duration_ms === "number" ? item.duration_ms : 0,
    album: {
      name: mapTrackAlbumName(item),
      images: mapTrackAlbumImages(item),
    },
  })).filter((t) => t.id && t.uri.startsWith("spotify:track:"));
}

export async function getTrackRaw(
  input: string,
): Promise<SpotifySearchTrackJson | null> {
  const uri = resolveSpotifyTrackUri(input);
  if (!uri) return null;
  const id = spotifyTrackIdFromUri(uri);
  if (!id) return null;

  return getTrackRawById(id);
}

export async function getTrackRawById(
  id: string,
): Promise<SpotifySearchTrackJson | null> {
  const trackId = id.trim();
  if (!/^[a-zA-Z0-9]+$/.test(trackId)) return null;

  const admin = createServiceRoleClient();
  const token = await getValidAccessToken(admin);
  const item = await spotifyFetchJson<Record<string, unknown>>(
    token,
    `/tracks/${encodeURIComponent(trackId)}`,
  );

  const track: SpotifySearchTrackJson = {
    id: String(item.id ?? ""),
    name: String(item.name ?? ""),
    artists: Array.isArray(item.artists)
      ? (item.artists as { name?: string }[]).map((a) => ({
          name: String(a.name ?? ""),
        }))
      : [],
    uri: String(item.uri ?? `spotify:track:${trackId}`),
    preview_url:
      item.preview_url === null || typeof item.preview_url === "string"
        ? item.preview_url
        : null,
    external_urls:
      item.external_urls && typeof item.external_urls === "object"
        ? (item.external_urls as { spotify?: string })
        : {},
    duration_ms: typeof item.duration_ms === "number" ? item.duration_ms : 0,
    album: {
      name: mapTrackAlbumName(item),
      images: mapTrackAlbumImages(item),
    },
  };

  if (!track.id || !track.uri.startsWith("spotify:track:")) return null;
  return track;
}

export async function fetchSpotifyCurrentUserId(accessToken: string): Promise<string> {
  const me = await spotifyFetchJson<{ id?: string }>(accessToken, "/me");
  if (!me.id?.trim()) throw new Error("Spotify /me returned no user id");
  return me.id.trim();
}

export async function createPlaylist(
  spotifyUserId: string,
  name: string,
  accessToken: string,
): Promise<{ id: string }> {
  const created = await spotifyFetchJson<{ id?: string }>(
    accessToken,
    `/users/${encodeURIComponent(spotifyUserId)}/playlists`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        name,
        /** Listed on the OAuth (admin) Spotify profile; pair members use app auth, not their own Spotify. */
        public: true,
        description: "Deer Diary pair playlist (auto-managed).",
      }),
    },
  );
  if (!created.id) throw new Error("Spotify create playlist returned no id");
  return { id: created.id };
}

export async function addTrackToPlaylistAtPosition0(
  playlistId: string,
  trackUri: string,
  accessToken: string,
): Promise<void> {
  await spotifyFetchJson<unknown>(
    accessToken,
    `/playlists/${encodeURIComponent(playlistId)}/tracks`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        uris: [trackUri],
        position: 0,
      }),
    },
  );
}

async function buildPairPlaylistName(
  admin: SupabaseClient,
  pairId: string,
): Promise<string> {
  const { data: pair, error: pairErr } = await admin
    .from("pairs")
    .select("user_a_id, user_b_id")
    .eq("id", pairId)
    .maybeSingle();

  if (pairErr) throw new Error(pairErr.message);
  if (!pair) throw new Error("Pair not found for Spotify playlist");

  const userAId = pair.user_a_id as string;
  const userBId = pair.user_b_id as string;
  const { data: settings, error: settingsErr } = await admin
    .from("profile_settings")
    .select("user_id, display_name")
    .in("user_id", [userAId, userBId]);

  if (settingsErr) throw new Error(settingsErr.message);

  const names = new Map(
    (settings ?? []).map((row) => [
      row.user_id as string,
      typeof row.display_name === "string" && row.display_name.trim()
        ? row.display_name.trim()
        : null,
    ]),
  );

  const userAName = names.get(userAId) ?? "User A";
  const userBName = names.get(userBId) ?? "User B";
  return `Deer Diary - ${userAName} & ${userBName}`;
}

export async function getOrCreatePlaylistForPair(
  admin: SupabaseClient,
  pairId: string,
): Promise<string> {
  const { data: existing } = await admin
    .from("pair_spotify_playlists")
    .select("spotify_playlist_id")
    .eq("pair_id", pairId)
    .maybeSingle();

  if (existing?.spotify_playlist_id) return existing.spotify_playlist_id;

  const token = await getValidAccessToken(admin);
  const row = await readAdminRow(admin);
  let spotifyUserId = row?.spotify_user_id?.trim();
  if (!spotifyUserId) {
    spotifyUserId = await fetchSpotifyCurrentUserId(token);
    await updateAdminRow(admin, { spotify_user_id: spotifyUserId });
  }

  const name = await buildPairPlaylistName(admin, pairId);
  const { id: playlistId } = await createPlaylist(spotifyUserId, name, token);
  const now = new Date().toISOString();

  const { error } = await admin.from("pair_spotify_playlists").insert({
    pair_id: pairId,
    spotify_playlist_id: playlistId,
    playlist_name: name,
    created_at: now,
    updated_at: now,
  });

  if (error) {
    if (error.code === "23505") {
      const { data: again } = await admin
        .from("pair_spotify_playlists")
        .select("spotify_playlist_id")
        .eq("pair_id", pairId)
        .maybeSingle();
      if (again?.spotify_playlist_id) return again.spotify_playlist_id;
    }
    throw new Error(error.message);
  }

  return playlistId;
}

/**
 * After diary save: add selected track to the pair playlist (position 0).
 * Failures are swallowed — diary persistence remains authoritative.
 */
export async function trySyncTrackToPairPlaylist(
  pairId: string,
  spotifyTrackUrl: string | null | undefined,
): Promise<void> {
  const uri = resolveSpotifyTrackUri(spotifyTrackUrl ?? null);
  if (!uri) return;

  try {
    const admin = createServiceRoleClient();
    const playlistId = await getOrCreatePlaylistForPair(admin, pairId);
    const token = await getValidAccessToken(admin);
    await addTrackToPlaylistAtPosition0(playlistId, uri, token);
  } catch (e) {
    console.warn("[spotify] playlist sync failed:", e instanceof Error ? e.message : e);
  }
}

export async function exchangeAuthorizationCodeForAdminTokens(code: string): Promise<void> {
  const { clientId, clientSecret } = requireSpotifyClientCredentials();
  const redirectUri = getSpotifyRedirectUri();
  if (!redirectUri) throw new Error("SPOTIFY_REDIRECT_URI is not set");

  const body = new URLSearchParams({
    grant_type: "authorization_code",
    code: code.trim(),
    redirect_uri: redirectUri,
  });

  const res = await fetch(`${ACCOUNTS}/api/token`, {
    method: "POST",
    headers: {
      Authorization: basicAuthHeader(clientId, clientSecret),
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body,
  });

  const json = (await res.json()) as Record<string, unknown>;
  if (!res.ok) {
    throw new Error(
      typeof json.error_description === "string"
        ? json.error_description
        : `Token exchange failed (${res.status})`,
    );
  }

  const accessToken = json.access_token as string | undefined;
  const refreshToken = json.refresh_token as string | undefined;
  const expiresIn = typeof json.expires_in === "number" ? json.expires_in : 3600;
  const scope = typeof json.scope === "string" ? json.scope : null;
  const tokenType = typeof json.token_type === "string" ? json.token_type : "Bearer";

  if (!accessToken?.trim() || !refreshToken?.trim()) {
    throw new Error("Token exchange missing access_token or refresh_token");
  }

  const admin = createServiceRoleClient();
  const spotifyUserId = await fetchSpotifyCurrentUserId(accessToken.trim());
  const expiresAtIso = new Date(Date.now() + expiresIn * 1000).toISOString();

  const { error: upErr } = await admin.from("spotify_admin").upsert(
    {
      id: 1,
      access_token: accessToken.trim(),
      refresh_token: refreshToken.trim(),
      expires_at: expiresAtIso,
      scope,
      token_type: tokenType,
      spotify_user_id: spotifyUserId,
      updated_at: new Date().toISOString(),
    },
    { onConflict: "id" },
  );
  if (upErr) throw new Error(upErr.message);
}
