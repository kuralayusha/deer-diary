import Link from "next/link";
import { notFound } from "next/navigation";

import {
  getSpotifyAdminSetupSecret,
  getSpotifyRedirectUri,
  tryGetSpotifyClientId,
} from "@/lib/spotify/env";
import {
  SPOTIFY_ADMIN_OAUTH_SCOPES,
  tryBuildSpotifyAdminAuthorizeURL,
} from "@/lib/spotify/oauth-admin";

export const metadata = {
  robots: "noindex, nofollow",
};

type PageProps = {
  searchParams: Promise<{ setup_token?: string }>;
};

export default async function SpotifyAdminConnectionPage({ searchParams }: PageProps) {
  const sp = await searchParams;
  const setupSecret = getSpotifyAdminSetupSecret();
  const token = sp.setup_token?.trim();

  if (setupSecret) {
    if (!token || token !== setupSecret) {
      notFound();
    }
  }

  const redirectUri = getSpotifyRedirectUri();
  const clientId = tryGetSpotifyClientId();
  const auth = tryBuildSpotifyAdminAuthorizeURL();

  const callbackPath = "/api/admin/spotify/oauth/callback";

  return (
    <main className="mx-auto max-w-2xl px-6 py-12">
      <h1 className="text-xl font-semibold tracking-tight">Spotify admin connection</h1>
      <p className="mt-2 text-sm text-neutral-600 dark:text-neutral-400">
        One-time OAuth for the server-side Spotify user (search, pair playlists). Not indexed.
      </p>

      {!setupSecret ? (
        <div
          className="mt-6 rounded-lg border border-amber-300 bg-amber-50 p-4 text-sm text-amber-950 dark:border-amber-700 dark:bg-amber-950/40 dark:text-amber-100"
          role="status"
        >
          <strong className="font-semibold">Protect this page:</strong> set{" "}
          <code className="rounded bg-black/10 px-1 py-0.5 font-mono text-xs dark:bg-white/10">
            SPOTIFY_ADMIN_SETUP_SECRET
          </code>{" "}
          in your server environment, then open{" "}
          <code className="rounded bg-black/10 px-1 py-0.5 font-mono text-xs dark:bg-white/10">
            /admin/spotify-admin-connection?setup_token=YOUR_SECRET
          </code>
          .
        </div>
      ) : null}

      <section className="mt-8 space-y-6 text-sm leading-relaxed">
        <div>
          <h2 className="font-semibold text-neutral-900 dark:text-neutral-100">
            1. Spotify Developer Dashboard
          </h2>
          <p className="mt-1 text-neutral-600 dark:text-neutral-400">
            Open your app → <strong>Settings</strong>. Copy the <strong>Client ID</strong> and{" "}
            <strong>Client secret</strong> into{" "}
            <code className="rounded bg-neutral-100 px-1 font-mono dark:bg-neutral-800">
              SPOTIFY_CLIENT_ID
            </code>{" "}
            and{" "}
            <code className="rounded bg-neutral-100 px-1 font-mono dark:bg-neutral-800">
              SPOTIFY_CLIENT_SECRET
            </code>{" "}
            (Vercel / <code className="font-mono">.env.local</code>). They must be from the{" "}
            <em>same</em> app — mismatch causes <strong>invalid_client</strong>.
          </p>
        </div>

        <div>
          <h2 className="font-semibold text-neutral-900 dark:text-neutral-100">
            2. Redirect URI (must match exactly)
          </h2>
          <p className="mt-1 text-neutral-600 dark:text-neutral-400">
            Add this URL under <strong>Redirect URIs</strong> in the Dashboard (character-for-character,
            including <code className="font-mono">https</code>, no trailing slash unless part of your env):
          </p>
          <pre className="mt-2 overflow-x-auto rounded-lg border border-neutral-200 bg-neutral-50 p-3 font-mono text-xs dark:border-neutral-700 dark:bg-neutral-900">
            {redirectUri ?? "(Set SPOTIFY_REDIRECT_URI — e.g. https://YOUR_DOMAIN/api/admin/spotify/oauth/callback)"}
          </pre>
          <p className="mt-2 text-neutral-600 dark:text-neutral-400">
            Set the same value as{" "}
            <code className="rounded bg-neutral-100 px-1 font-mono dark:bg-neutral-800">
              SPOTIFY_REDIRECT_URI
            </code>
            . The authorize link and token exchange both use it — any typo causes{" "}
            <strong>invalid_client</strong> or redirect errors.
          </p>
        </div>

        <div>
          <h2 className="font-semibold text-neutral-900 dark:text-neutral-100">
            3. Callback route (fixed path)
          </h2>
          <p className="mt-1 text-neutral-600 dark:text-neutral-400">
            OAuth returns to your deployment at:
          </p>
          <pre className="mt-2 overflow-x-auto rounded-lg border border-neutral-200 bg-neutral-50 p-3 font-mono text-xs dark:border-neutral-700 dark:bg-neutral-900">
            {redirectUri ? redirectUri : `https://YOUR_DOMAIN${callbackPath}`}
          </pre>
        </div>

        <div>
          <h2 className="font-semibold text-neutral-900 dark:text-neutral-100">
            4. Scopes (authorize request)
          </h2>
          <pre className="mt-2 overflow-x-auto rounded-lg border border-neutral-200 bg-neutral-50 p-3 font-mono text-xs whitespace-pre-wrap dark:border-neutral-700 dark:bg-neutral-900">
            {SPOTIFY_ADMIN_OAUTH_SCOPES}
          </pre>
        </div>

        <div>
          <h2 className="font-semibold text-neutral-900 dark:text-neutral-100">
            5. Env checklist (server-only)
          </h2>
          <ul className="mt-2 list-inside list-disc space-y-1 text-neutral-600 dark:text-neutral-400">
            <li>
              <code className="font-mono">SPOTIFY_CLIENT_ID</code>
              {clientId ? (
                <span className="ml-2 font-mono text-neutral-700 dark:text-neutral-300">
                  {clientId}
                </span>
              ) : (
                <span className="ml-2 text-red-600 dark:text-red-400">missing</span>
              )}
            </li>
            <li>
              <code className="font-mono">SPOTIFY_CLIENT_SECRET</code> — present on server only
            </li>
            <li>
              <code className="font-mono">SPOTIFY_REDIRECT_URI</code> — exactly matches Dashboard + URL above
            </li>
          </ul>
        </div>

        <div>
          <h2 className="font-semibold text-neutral-900 dark:text-neutral-100">
            6. Connect
          </h2>
          <p className="mt-1 text-neutral-600 dark:text-neutral-400">
            Opens Spotify login/consent; after approval you should see “Spotify admin tokens saved”.
          </p>
          {auth.ok ? (
            <Link
              className="mt-3 inline-flex rounded-lg bg-[#1DB954] px-4 py-2.5 text-sm font-medium text-black hover:opacity-90"
              href={auth.url}
            >
              Connect Spotify (authorize)
            </Link>
          ) : (
            <p className="mt-2 rounded-lg border border-red-300 bg-red-50 p-3 text-red-900 dark:border-red-800 dark:bg-red-950/40 dark:text-red-100">
              Cannot build authorize URL: {auth.message}
            </p>
          )}
        </div>
      </section>
    </main>
  );
}
