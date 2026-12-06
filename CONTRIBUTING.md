# Contributing

Thanks for taking a look.

1. Open an issue first for anything larger than a small fix.
2. Keep pull requests focused on one change.
3. For server changes, run `npm test && npx tsc --noEmit && npm run lint && npm run build` in `server/`.
4. For app changes, build and try them in a simulator.
5. User-facing strings go through the string catalog (`Localizable.xcstrings`), with English as the base.
6. Schema changes need both the file in `server/sql/` and a migration in `server/sql/migrations/`.

Never commit keys, tokens or `.env` files.
