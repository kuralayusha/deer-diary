import Foundation

/// Replace placeholders before running the app (see `login-entegrasyon.md`).
enum AppConfig {
  /// `true` when the app is rendered inside Xcode SwiftUI Preview (Canvas).
  static var isRunningInPreviews: Bool {
    ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
  }

  /// Use this guard in startup/network code to skip heavy work during previews.
  static var shouldEnableLiveServices: Bool {
    !isRunningInPreviews
  }

  /// Supabase project URL, e.g. `https://xxxx.supabase.co`
  static let supabaseURL = URL(string: "https://YOUR_PROJECT.supabase.co")!

  /// Supabase Dashboard → Settings → API → **anon public** key (safe to embed in the client).
  static let supabaseAnonKey =
    "YOUR_SUPABASE_ANON_KEY"

  /// OAuth redirect used by Supabase Auth + `ASWebAuthenticationSession`.
  /// - Scheme must be `gammydiary` (see `Info.plist` → `CFBundleURLSchemes`).
  /// - Supabase Dashboard → Authentication → URL Configuration → **Redirect URLs**: add `gammydiary://*`
  ///   (or the exact URL below). Must match `redirectToURL` in `SupabaseClient+App.swift`.
  static let oauthRedirectURL = URL(string: "gammydiary://auth-callback")!

  /// Next.js API base (no trailing slash). Must be the **same origin** as your deployed App Router (`/api/*`).
  /// If this points at the wrong host or an old preview deployment, requests return **HTML 404** instead of JSON.
  /// Production: your Vercel (or custom) URL, e.g. `https://<project>.vercel.app`.
  static let apiBaseURL = URL(string: "https://your-app.example.com")!

  /// HTTPS kök (Universal Link davet). `Info.plist` → `InviteWebBaseURL`; `GammyDiary.entitlements` içindeki `applinks:` host ile aynı domain olmalı.
  static var inviteWebBaseURL: URL {
    if let s = Bundle.main.object(forInfoDictionaryKey: "InviteWebBaseURL") as? String,
      let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)),
      u.scheme == "https" || u.scheme == "http"
    {
      return u
    }
    return URL(string: "https://your-app.example.com")!
  }

  static func universalInviteURL(code: String) -> URL {
    inviteWebBaseURL
      .appendingPathComponent("invite", isDirectory: false)
      .appendingPathComponent(code, isDirectory: false)
  }
}
