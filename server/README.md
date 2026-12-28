# BonkBoard server

A Cloudflare Worker between the app and the MyInstants API. It keeps the API token out of the app, and shares MyInstants' limit of 100 requests an hour across everyone by reusing answers.

The released app does not use it yet.

## API

- `GET /v1/sounds?q=airhorn&page=1` searches. Leave out `q` for the list MyInstants shows by default. Returns `{ "sounds": [...], "nextPage": 2 }`; `nextPage` is null on the last page.
- `GET /v1/sounds/<slug>` returns one sound.

A sound has `name`, `slug`, `audioURL`, `pageURL` and `color` (`#RRGGBB` or null). The app plays `audioURL` straight from MyInstants, which doesn't count toward the limit. The API doesn't say who uploaded a sound, so credit it by linking `pageURL`.

Errors are `{ "error": "..." }`: 400 for a bad request, 404 for no such sound, 429 when one person has asked too much, 503 when the shared limit is used up, and 502 when MyInstants can't be reached. 429 and 503 have a `Retry-After` header.

## Limits

Set in `LIMITS` in `src/lookup.js`.

- At most 90 requests an hour go to MyInstants, and at most 30 for one client. A client is an IPv4 address or an IPv6 /64, kept in memory only.
- Answers are reused for a day, or up to a week if MyInstants can't be asked. After that they are deleted.
- Request logging is off, because it would record people's searches. Keep `docs/privacy.html` true if that changes.

## Run and deploy

Needs Node 22 or later. `npm test` runs the tests; they don't contact MyInstants.

To run it locally, put `MYINSTANTS_TOKEN=...` in `server/.dev.vars`, which git ignores, then `npm run dev`.

To deploy, from this folder: `npm install`, `npx wrangler login`, `npm run deploy`, then `npx wrangler secret put MYINSTANTS_TOKEN` and paste the token from your MyInstants account settings. To replace the token later, run the last command again.
