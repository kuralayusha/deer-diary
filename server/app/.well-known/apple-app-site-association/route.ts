import { NextResponse } from "next/server";

/**
 * Apple Universal Links — host kökünde `/.well-known/apple-app-site-association` olmalı.
 * @see https://developer.apple.com/documentation/xcode/supporting-associated-domains
 */
export async function GET() {
  const appId =
    process.env.NEXT_PUBLIC_IOS_APP_ID?.trim() || "TEAMID.dev.yusha.GammyDiary";

  const body = {
    applinks: {
      apps: [] as string[],
      details: [
        {
          appID: appId,
          paths: ["/invite/*"],
        },
      ],
    },
  };

  return NextResponse.json(body, {
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "public, max-age=3600",
    },
  });
}
