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

`GoogleService-Info.plist` and the Google URL scheme in `Info.plist` hold placeholders.
The current Google sign-in goes through Supabase OAuth and does not read them.

In Supabase → Authentication:

1. Enable the Apple and Google providers.
2. Add `gammydiary://*` to the redirect URLs.

Never put the service role key in the app.

## Run

Open `GammyDiary/GammyDiary.xcodeproj`, let Swift Package Manager resolve
dependencies, pick a simulator and run.
