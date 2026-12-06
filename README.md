<p align="center">
  <img src="client/GammyDiary/GammyDiary/Assets.xcassets/AppIcon.appiconset/deediary.png" width="128" alt="Deer Diary icon">
</p>

<h1 align="center">Deer Diary</h1>

<p align="center">A private shared diary for two. Write your day to unlock your partner's.</p>

<p align="center">
  SwiftUI iOS app · Next.js API · Supabase · MIT licensed
</p>

## The idea

Two people pair up with an invite code. Each day both can write an entry: how
they felt, what happened, a few photos. Your partner's entry for a date stays
locked until you have written your own. No feed, no followers, just the two of you.

## Features

- **Blind entry:** the reveal rule is enforced by the API and by database row level security.
- **Daily entry:** three mood axes (stressed–relaxed, sad–happy, tired–energetic),
  a journal, and optional daily, food and outfit photos.
- **Timeline:** one card per day, long quiet stretches collapsed, time zone aware.
- **Dashboard:** shared streak, emotional sync, mood trends and a "relationship pulse" score.
- **Pairing:** random invite codes and invite links, relationship milestones.
- **Sign in** with Apple or Google, through Supabase Auth.
- **Languages:** English and Turkish.

## How it fits together

```
┌──────────────────┐   HTTPS + Supabase JWT   ┌──────────────────┐
│  client/         │ ───────────────────────► │  server/         │
│  SwiftUI app     │                          │  Next.js API     │
└────────┬─────────┘                          └────────┬─────────┘
         │ sign-in, own profile                        │ data, signed photo URLs
         ▼                                             ▼
        ┌──────────────────────────────────────────────────┐
        │  Supabase: Auth · Postgres (RLS) · Storage        │
        └──────────────────────────────────────────────────┘
```

| Folder | What it is |
|---|---|
| [`client/`](client/) | iOS app (SwiftUI, supabase-swift) |
| [`server/`](server/) | REST API (Next.js App Router, TypeScript) and SQL schema |

## Getting started

1. Create a [Supabase](https://supabase.com) project.
2. Set up the database and run the API: [server/README.md](server/README.md).
3. Point the app at your project and API, then run it from Xcode: [client/README.md](client/README.md).

## Project status

This started as a personal project and is shared as is. It works as an MVP.

### Not implemented, on purpose

**Delete Account** and **Broke Pair** are screens only: neither changes anything on
the server. Both mean irreversibly deleting shared diary data, and I did not want
to risk losing my own entries while working on them. An App Store release would
need real account deletion.

**Sign in with Apple** is wired up in the code, but the Xcode target does not have the
capability. Add it with your own Apple Developer team (see [client/README.md](client/README.md)).

### Worth knowing

- Accepting a new invite while already paired does delete the old shared diary,
  after a confirmation in the app.
- The server has tests; the iOS app does not.

Earlier versions had a Spotify "song of the day" and a shared playlist. They were
removed because Spotify developer API access is no longer available to the project.
The code is still visible in the git history.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).
To report a vulnerability, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE) © 2026 Yusha Kuralay
