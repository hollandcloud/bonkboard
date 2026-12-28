# BonkBoard: agent instructions

An iOS soundboard (SwiftUI, iOS 17+). `README.md` describes the app and its layout.

- Use American English in everything people read: app text, docs, store copy, App Review replies, emails, comments and commit messages (color, organize, license, catalog; December 25, 2026). No British spellings.
- The Xcode project is generated: edit `project.yml`, then `make project`. Never edit or commit `BonkBoard.xcodeproj`.
- `make test` runs the unit tests; `make ui-test SEED_AUDIO=<folder of short audio files>` seeds a simulator and runs the UI tests. Both default to an iPhone Duo simulator (`SIM=<udid>` to change).
- UI tests share one seeded library and are not reset between tests: give each test its own buttons to move.
- Sheets with Save, Cancel or Done in the navigation bar call `keepsNavigationBar()`; a sideways scroller is `.clipped()`. Both are for the iPhone Duo's cover display.
- The app makes no network requests. The MyInstants import was removed before the first release because it read the site's web pages; don't bring it back except through their API, with their permission.
- `server/` is a Cloudflare Worker that calls the MyInstants API for the app; see `server/README.md`. Run `npm test` there after a change. The token is a Worker secret: never put it in the app or the repo.
- MyInstants approved API use on December 26, 2026, by email. Their conditions: 100 requests an hour per token; caching is fine, but "ideally you should save the URL and call it directly". Their API terms require "Powered by Myinstants" with the logo, attribution, and no suggestion that they endorse the app.
- `make testflight BUILD_NUMBER=YYYYMMDD.NN` archives and uploads. The build number must go up on every upload.
- The app collects no data. Anything that adds a network request or a permission must be reflected in `docs/privacy.html`.
- `scripts/asc.py METHOD /v1/path [body.json]` calls the App Store Connect API. It needs `ASC_KEY_ID` and `ASC_ISSUER_ID` in the environment and the key at `~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8`. No key is in the repo.
