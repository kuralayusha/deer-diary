"use client";

import { useEffect } from "react";

const APP_SCHEME = "gammydiary";

export function InviteOpenApp({ code }: { code: string }) {
  useEffect(() => {
    const q = encodeURIComponent(code);
    window.location.href = `${APP_SCHEME}://invite?code=${q}`;
  }, [code]);

  return (
    <main style={{ fontFamily: "system-ui", padding: 24, maxWidth: 480 }}>
      <h1 style={{ fontSize: 20, marginBottom: 12 }}>Opening Gammy Diary…</h1>
      <p style={{ color: "#444", lineHeight: 1.5 }}>
        If the app does not open, install Gammy Diary and tap the invite link again, or copy this
        code into the app: <strong>{code}</strong>
      </p>
    </main>
  );
}
