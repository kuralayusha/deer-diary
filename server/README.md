# Deer Diary server

REST API built with the Next.js App Router, backed by Supabase.

## Requirements

Node.js 22+ and a Supabase project.

## Database

In the Supabase SQL editor, run the files in [`sql/`](sql/) in numeric order,
`01` to `23`. They create the tables, row level security policies, the signup
trigger, the private `diary-media` storage bucket and the invite function.

- `sql/99_reset_database.sql` **deletes all app data**. It is for development only and is not part of setup.
- `sql/migrations/` is only for databases created from an older version of this schema.
  Run them in order before deploying the new server.

## Run

```bash
cp .env.example .env.local   # then fill in your Supabase values
npm install
npm run dev                  # http://localhost:3000
```

| Variable | Required | Description |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | yes | Project URL |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | yes | Anon key |
| `SUPABASE_SERVICE_ROLE_KEY` | yes | Server only, bypasses RLS |
| `SUPABASE_DIARY_MEDIA_BUCKET` | no | Default `diary-media` (the SQL assumes this name) |
| `SUPABASE_SIGNED_READ_TTL_SECONDS` | no | Photo URL lifetime, default `3600` |
| `NEXT_PUBLIC_IOS_APP_ID` | no | `TEAMID.bundle.id`, enables Universal Links |

It deploys to Vercel or any host that runs Next.js. Set the project root to `server/`.

## API

Every `/api` route expects `Authorization: Bearer <Supabase access token>`.

| Method and path | Purpose |
|---|---|
| `GET /api/me` | User, settings and active pair |
| `POST /api/me/bootstrap` | Create missing profile rows |
| `PATCH /api/me/settings` | Name, language, time zone |
| `GET, POST /api/pair-invites` | List or create your invite |
| `GET /api/pair-invites/preview` | Check a code |
| `POST /api/pair-invites/accept` | Pair up |
| `GET /api/pairs`, `GET /api/pairs/{pairId}` | Pairs you belong to |
| `GET .../milestones`, `POST .../milestones` | Relationship dates (`PATCH`, `DELETE` on `/{id}`) |
| `POST .../milestones/setup` | First-time milestone setup |
| `PATCH .../diary-settings` | Pair preferences |
| `GET .../diary-timeline` | Day cards and lock state |
| `GET .../diary-entry-detail?date=` | One day, with signed photo URLs |
| `GET, POST .../diary-entries` | List or create entries (`GET`, `PATCH`, `DELETE` on `/{entryId}`) |
| `POST .../diary-uploads` | Upload and compress a photo |
| `POST .../diary-uploads/sign` | Signed upload URL |
| `GET .../dashboard` | Streak, sync and trends |

`...` stands for `/api/pairs/{pairId}`.

## Security model

- Partner entries are readable only after you write your own for the same date.
- Photos live in a private bucket under `pairs/{pairId}/users/{userId}/`. Clients can
  reach only their own folder; partner photos are served as short-lived signed URLs.
- The service role key is used only on the server, after the caller is authenticated.
- Invite codes are random. Accepting one runs as a single locked database transaction.
- Dashboard averages and photo counts leave out partner entries you have not unlocked.

## Checks

Tests run the real SQL schema in an in-memory Postgres, so no Supabase project is needed.

```bash
npm test && npx tsc --noEmit && npm run lint && npm run build
```
