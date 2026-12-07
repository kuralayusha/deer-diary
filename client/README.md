# Deer Diary iOS client

SwiftUI app. The Xcode project is in `GammyDiary/` ("Gammy Diary" was the working title).

## Requirements

Xcode 26+, iOS 26+, and a running [server](../server/README.md).

## Configure

Replace the placeholders:

| Where | What |
|---|---|
| `GammyDiary/GammyDiary/AppConfig.swift` | `supabaseURL`, `supabaseAnonKey`, `apiBaseURL`, invite URL fallback |
| `GammyDiary/GammyDiary/Info.plist` | `InviteWebBaseURL` |
| `GammyDiary/GammyDiary/GammyDiary.entitlements` | `applinks:` domain |
| Xcode → Signing & Capabilities | Your team and bundle identifier; add **Sign in with Apple** |

The Google URL scheme in `Info.plist` holds a placeholder. `GoogleService-Info.plist` is not in the repo (it is git-ignored). The current Google sign-in goes through Supabase OAuth and does not read it; add your own file only if you wire up Firebase.

In Supabase → Authentication:

1. Enable the Apple and Google providers.
2. Add `gammydiary://*` to the redirect URLs.

Never put the service role key in the app.

## Run

Open `GammyDiary/GammyDiary.xcodeproj`, let Swift Package Manager resolve
dependencies, pick a simulator and run.
