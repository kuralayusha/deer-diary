import { NextResponse } from "next/server";

/**
 * Apple Universal Links — host kökünde `/.well-known/apple-app-site-association` olmalı.
 * @see https://developer.apple.com/documentation/xcode/supporting-associated-domains
 */
export async function GET() {
  // "<TEAM_ID>.<bundle id>"; Universal Links stay off until it is configured.
  const appId = process.env.NEXT_PUBLIC_IOS_APP_ID?.trim();

  const body = {
    applinks: {
      apps: [] as string[],
      details: appId ? [{ appID: appId, paths: ["/invite/*"] }] : [],
    },
  };

  return NextResponse.json(body, {
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "public, max-age=3600",
    },
  });
}
