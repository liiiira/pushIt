# pushIt

Schedule one short vertical video to YouTube, Instagram, TikTok, Facebook and more, then edit or delete it everywhere from one place.

Android app built with Flutter.

## Status

All 54 designed screens run in light mode (Fog, the default) and dark mode, on either of two data sources:
- **fake in-memory data** (the default, `DATA_SOURCE=fake`), with switchable scenarios;
- **the Django REST API** in `backend/` (`DATA_SOURCE=remote`): accounts, Google sign-in, video storage, scheduling with Celery, push notifications (FCM) and email.

YouTube is real on a server that has its keys (`docs/BACKEND.md` §5 and §6). The other platforms and plan purchases are sandboxes for now: no other platform adapter or Google Play billing exists yet (`docs/PLAN.md`, Phase 3). The demo server runs `config.settings.demo`, which turns both sandboxes on (`docs/BACKEND.md` §8).

## Requirements

- Flutter 3.50.0, stable channel (the version CI uses), with Dart 3.14 or later.
- The Android SDK, and a device or emulator running Android.

## Getting started

```sh
git config core.hooksPath .githooks   # once per clone: commit-message checks
flutter pub get
flutter gen-l10n
flutter run
```

## On the API, with push notifications

The app runs on the backend in `backend/` with `--dart-define=DATA_SOURCE=remote` (see CLAUDE.md for the server). Push notifications need a Firebase project:

1. In the Firebase console, add an Android app with the package `app.pushit.pushit` and download its `google-services.json`.
2. Turn it into the app's Firebase values, in the git-ignored `secrets/` folder:
   ```sh
   mkdir -p secrets && tool/firebase_defines.sh path/to/google-services.json > secrets/firebase.json
   ```
3. Run or build with them:
   ```sh
   flutter run --dart-define=DATA_SOURCE=remote --dart-define=API_BASE_URL=http://localhost:8000 \
     --dart-define-from-file=secrets/firebase.json
   ```
4. On the server, set `PUSH_SENDER=pushit.activity.push.FcmSender` and `FCM_CREDENTIALS_FILE` to the project's service-account key (`backend/.env.example`).

Without the Firebase values the app runs as before, with no push. Messages are data-only: in the background the app writes and shows the notification itself; in the foreground it refreshes, and G1 handles a waiting assisted post.

## On the API, with Google sign-in

"Continue with Google" needs the Web OAuth client id that the server lists in `GOOGLE_CLIENT_IDS`. `docs/BACKEND.md` §6 says how to create it and the Android clients:

```sh
flutter run --dart-define=DATA_SOURCE=remote --dart-define=API_BASE_URL=http://localhost:8000 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>
```

It can go with the Firebase values above. Without it, Google sign-in on the API fails at once; the fakes need nothing.

## Fake-data scenarios

The app starts on a scenario chosen at build time:

```sh
flutter run --dart-define=SCENARIO=firstUse
```

| Scenario | What you see |
|---|---|
| `populated` (default) | Pro plan, 4 of 10 accounts, and the posts and drafts from the designs |
| `firstUse` | No accounts and no posts: the first-use checklist on home |
| `freeLimit` | Free plan, 3 of 3 accounts, and 10 of 10 videos this month |
| `offline` | No connection, with the populated data cached |
| `error` | Every list load fails, so the pages show their error state |
| `slow` | Two seconds of latency, so the pages show their loading skeletons |

An unknown name falls back to `populated`. Every scenario starts signed out. Sign in with Google, or with any well-formed email and any password. New accounts need a password of at least 8 characters.

## Developer menu

Debug builds add **Settings → Developer menu**. It can:

- switch the fake data to another scenario, which restarts the app on it;
- skip onboarding and sign in as the sample creator;
- simulate an assisted reminder notification;
- open the components gallery.

Release builds leave it out.

## Checks

```sh
tool/check.sh
```

It runs `flutter gen-l10n`, the format check, `flutter analyze --fatal-infos` and `flutter test`. CI runs the same checks on every pull request and rejects AI-attribution lines in commits.

## Build

```sh
flutter build apk --release        # an APK to install by hand
flutter build appbundle --release  # what Google Play takes
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`, and the bundle to `build/app/outputs/bundle/release/app-release.aab`.

Both are signed with the debug key for now (`android/app/build.gradle.kts`). Before the first Google Play upload, create an upload key and give the release build its own signing config.

### The demo APK (a public demo server)

Against a server on `config.settings.demo` (sandbox platforms and purchases, `backend/.env.prod.example`):

```sh
flutter build apk --release \
  --dart-define=DATA_SOURCE=remote --dart-define=API_BASE_URL=https://<demo host> \
  --dart-define-from-file=secrets/firebase.json \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<Web OAuth client id> \
  --dart-define=SANDBOX_PURCHASES=true
```

`SANDBOX_PURCHASES` makes plan purchases sandbox ones, as debug builds do; a real release leaves it out until Google Play billing exists.

## Project layout

```
lib/
  app/        shell, router, app root
  core/       design system, theme, l10n, shared widgets
  domain/     entities, enums, repository interfaces, rules
  data/       fake repositories, fixtures, scenarios
  features/   one folder per screen group
test/         mirrors lib/
docs/         plan, architecture, conventions, domain, tokens, screens, design PDF
tool/         check.sh
```

## Documentation

| Doc | Content |
|---|---|
| [`docs/PLAN.md`](docs/PLAN.md) | Phases, ownership, sync points |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Layers, folders, dependency injection, router, scenarios |
| [`docs/CONVENTIONS.md`](docs/CONVENTIONS.md) | Code style, naming, l10n, tests, git |
| [`docs/DOMAIN.md`](docs/DOMAIN.md) | Entities, enums, repository interfaces, business rules |
| [`docs/DESIGN_TOKENS.md`](docs/DESIGN_TOKENS.md) | Colours, type, radii, spacing, sizes |
| [`docs/SCREENS.md`](docs/SCREENS.md) | Every screen: route, owner, states, design pages |
| [`docs/design/pushIt_UI_Light_and_Dark.pdf`](docs/design/pushIt_UI_Light_and_Dark.pdf) | The design, light and dark |

## Contributing

- Branch from `main` and open a pull request.
- Run `tool/check.sh` before pushing.
- Merge with a squash once every check passes.
- Commit subjects follow Conventional Commits; the commit-msg hook checks them.

See [`docs/CONVENTIONS.md`](docs/CONVENTIONS.md) for the details.
