# Plan — pushIt (MVP and backend phase)

## Goal

All 54 screens from `docs/design/pushIt_UI_Light_and_Dark.pdf` running in Flutter (Android), in light (Fog) and dark mode, on fake in-memory data behind repository interfaces. When the Django REST backend arrives later, it replaces only `lib/data`.

> **Since 2026-12-06, Agent A works alone and owns every path, Agent B's included.** The split and ownership tables below record who built what. New dependencies still get their own `build(deps)` PR; nothing is announced in an issue any more.

## Split

| | Agent A | Agent B |
|---|---|---|
| Layers | Foundation, `lib/app`, `lib/core` (design system, l10n setup, core types), test helpers, CI | `lib/domain` (entities, interfaces, rules), `lib/data` (fakes, fixtures, scenarios) |
| Features | `onboarding`, `auth`, `home`, `activity`, `accounts`, `settings`, `plans`, `dev` | `composer`, `calendar`, `library`, `assisted` |
| Screens | A1–A8, B1–B3, C1–C6, H1–H7, I1–I3 (27) | D1–D13, E1–E4, F1–F7, G1–G3 (27) |

## Ownership

| Path | Owner | Others |
|---|---|---|
| `lib/app/**`, `lib/core/**` (except the ARB rule below), `test/helpers/**`, `test/architecture/**` | A | Issue `for-agent-a` |
| `pubspec.yaml`, `analysis_options.yaml`, `l10n.yaml`, `.github/**`, `tool/**`, `.githooks/**`, `CLAUDE.md`, `docs/*.md` | A | Issue `for-agent-a` |
| `lib/domain/**`, `lib/data/**` (including `lib/data/dependencies.dart`: `Dependencies` + `Dependencies.fake`) | B | Issue `for-agent-b`; mock with mocktail meanwhile |
| `android/**` (manifest, permissions, Gradle) | A | Ask in the `build(deps)` PR description or an issue, e.g. `<queries>` for `url_launcher`, notification setup |
| `lib/features/{onboarding,auth,home,activity,accounts,settings,plans,dev}/**` and their tests | A | — |
| `lib/features/{composer,calendar,library,assisted}/**` and their tests | B | — |
| `lib/core/l10n/arb/app_en.arb` | Both | Add only keys prefixed with your feature, in alphabetical order. `common…` keys are A's. |
| `docs/progress/agent-a.md` / `agent-b.md` | That agent only | — |
| New dependency | Requester | Its own PR `build(deps): add <pkg>`, announced in an issue |

**Things shared across ownership:** each is exported from its owner's barrel and used by the other.
- `showLimitReachedSheet` (H3): exported by `features/plans/plans.dart`, used by the composer.
- `showReconnectDialog` (C5): exported by `features/accounts/accounts.dart`, used by F4.
- Dev-menu "simulate assisted reminder": built by A in `features/dev`; it calls B's `PostsRepository`.

## Phases and sync points

| Phase | Agent A | Agent B | Gate |
|---|---|---|---|
| 0 | Foundation PR, then tag `foundation-v0` | Toolchain, `gh`, clone, then stop (no polling) until the human restarts it | B writes code only after `foundation-v0` exists |
| 1 | Design system (tokens, themes, shared widgets, `/dev/components` gallery), app shell, theme mode. Tokens PR first. | PR1 domain contracts and rules (merged ASAP), then PR2 fakes, fixtures, scenarios, `Dependencies.fake` | A's features wait for B's PR1; B's screens wait for A's design-system PRs |
| 2 | A1–A8 → B1–B3 → C1–C6 (export C5 early) → H1–H7 (export H3 early, Appearance row, Developer menu) → I1–I3 in the shell | F1–F7 → D1–D13 → E1–E4 → G1–G3 | — |
| 3 | QA: every owned screen × scenario × theme × 360/412 dp; prototype flow A1 → B1; `flutter build apk --release`; README | QA of owned screens; flow compose → schedule → calendar → library → edit → delete → assisted delete | Both: every screen reachable in some scenario |

## Communication

- **GitHub issues:** label `for-agent-a` / `for-agent-b`. Title: `[request] <what>`. Body: why, a proposed API or design, and what you are mocking meanwhile.
- **Progress files:** `docs/progress/agent-x.md`, one line per merged PR: date, PR number, what was merged, decisions taken.
- **Humans** relay anything urgent between the two machines.

---

# Backend phase

## Goal

Connect the app to a real backend and leave the cubits and widgets unchanged.
- **The backend:** a Django REST API in `backend/`, as the spec describes (§1, §5.4).
- **The app side:** `lib/data/remote/` implements the same repository interfaces behind `Dependencies.remote`. `main.dart` picks the data source with `--dart-define=DATA_SOURCE=fake|remote`.
- **What stays:** the fakes, scenarios and Developer menu, for tests and for `DATA_SOURCE=fake`.

Architecture: `docs/BACKEND.md`. Wire contract: `docs/API.md`.

## Split: by domain, full stack

Until 2026-12-06 (see the note at the top), each agent built the Django apps **and** the Flutter remote repositories for the features it already owned. Agent A now builds B's remaining slices (B3 to B7) too.

| | Agent A | Agent B |
|---|---|---|
| Django apps | `core`, `users`, `accounts`, `billing`, `activity` | `platforms`, `media`, `posts`, `publishing`, `captions` |
| Flutter remote | `lib/data/remote/http/` (client, tokens, errors, JSON, `RefreshBus`); auth, accounts, subscription, activity, notification settings, referral, feedback, connectivity, push | posts, media and the photo picker, caption suggestions; `Dependencies.remote` |
| Infrastructure | `backend/` root files, Compose, CI, `tool/`, deployment | — |
| Platforms | — | The adapter protocol, the sandbox adapter, real adapters |

## Ownership (added rows)

| Path | Owner | Others |
|---|---|---|
| `backend/` root files (`pyproject.toml`, `uv.lock`, `.python-version`, `Dockerfile`, `compose*.yaml`, `.env.example`, `openapi.yaml`), `backend/config/**`, `deploy/**` | A | Issue `for-agent-a` |
| `backend/pushit/{core,users,accounts,billing,activity}/**` and their tests | A | Issue `for-agent-a` |
| `backend/pushit/{platforms,media,posts,publishing,captions}/**` and their tests | B | Issue `for-agent-b` |
| Each app's `migrations/` | That app's owner | B's models may foreign-key only to `users.User` and `accounts.ConnectedAccount`; a new field on them is a `for-agent-a` issue |
| `docs/API.md` §1–§3, §6 | A | — |
| `docs/API.md` §4.x, `docs/api/examples/*`, `docs/api/cases/*` | The owner of that domain | — |
| `test/contract/<rule>_cases_test.dart` (Dart side of `docs/api/cases`), `backend/tests/` helpers (`contract.py`, `dart_enums.py`), `test/contract/contract_cases.dart` | Test files: the owner of the case file's domain. Helpers: A | — |
| `lib/data/remote/http/**` and A's remote repositories | A | — |
| B's remote repositories | B | — |
| `lib/data/dependencies.dart`, `lib/domain/**`, `lib/data/fake/**` | B (unchanged) | A requests constructor fields or interface changes in an issue |
| New Python dependency | Requester | Its own PR `build(deps): add <pkg>`, as with `pubspec.yaml` |

**Commit scopes:** `be-<app>` for the backend (`feat(be-posts): …`), `remote` for `lib/data/remote` (`feat(remote): posts repository`).

## Phases and sync points

| Phase | Agent A | Agent B | Gate |
|---|---|---|---|
| 0 | Backend foundation: skeleton, `core`, minimal `User` and `ConnectedAccount` models, CI job, gate script. Then the tag `backend-v0`. | Toolchain (`uv`, Docker or Podman). The Flutter-only **domain-delta PR** (below). Then stop until `backend-v0` exists (no polling). | B writes backend code only after `backend-v0` |
| 1 | Contract PR for A's domains: `docs/API.md` sections, examples, cases, and **working minimal services** B calls | Contract PR for B's domains, plus the `PlatformAdapter` protocol and a **working sandbox adapter** | Both merged before a slice that calls the other's code. Real minimal implementations, never `NotImplementedError` stubs |
| 2 | A1 users → A2 Flutter remote foundation → A3 accounts → A4 billing → A5 activity and settings → A6 push | B1 platforms → B2 media → B3 posts → B4 publishing → B5 edit and delete everywhere → B6 captions → B7 Flutter remote | B7 waits for A2 (`ApiClient`); tell the human when A2 is merged |
| 3 | Real Google sign-in, email provider, FCM, Play Billing verification, R2 bucket | Real adapters: YouTube, then Bluesky, then LinkedIn. Meta and TikTok in developer mode with testers. | Each waits for the humans' accounts and keys |
| 4 | Production Compose with Caddy on one server, backups, an alert for posts that have not started 5 min after their time (R4), privacy and data-deletion pages | Failure tests: worker killed mid-publish (no double post), network loss during upload, deletion retry | Both: emulator QA against the server, on the sandbox and then on real platforms |

### Agent A's backend PRs
- **Phase 0:**
  1. `build(be-core)`: skeleton.
  2. `feat(be-core)`: errors, base model, encryption, storage, OpenAPI.
  3. `feat(be-users)`: the custom `User` (first migration) and a minimal `ConnectedAccount`.
  4. `ci`: the backend job and `tool/check.sh [flutter|backend]`. Both jobs always run (a path-filtered required check never reports). The repo owner then makes the backend job required.
- **Phase 1:** `docs(api)` for A's sections, plus working `billing.services.entitlements_for`, `consume_post` and `release_post`, `activity.services.record` and `notify`, and `accounts.services.credentials_for`.
- **Phase 2:**
  - **A1:** register, sign-in, refresh, sign-out, me, Google, verify and reset pages, delete account.
  - **A2:** dio `ApiClient`, secure token store, refresh on 401, error mapping, JSON helpers, `RefreshBus`, `RemoteAuthRepository`, `DATA_SOURCE` and `API_BASE_URL` in `main.dart` and `AppRoot` (the scenario switcher stays fake-only), the INTERNET permission in the main manifest. Also check the package imports in `lib/data` against `test/architecture`.
  - **A3:** OAuth (state, PKCE, callback, deep link), the sandbox consent page, encrypted tokens, health, refresh and reconnect reminders, revoke on disconnect; `limit_reached` for the account limit and for X on Free.
  - **A4:** plans, subscription, `MonthlyUsage`, purchase (sandbox mode first), notifications endpoint, referral.
  - **A5:** activity feed (30 days), notification preferences, feedback, referral; `connectivity_plus`.
  - **A6:** devices, FCM sender honouring the preferences, `firebase_messaging`, refresh on a data message, a tap opening the right route (fix `held_navigation.dart`'s push-versus-go first; REVIEW.md, 2026-12-02).

### Agent B's backend PRs
- **Phase 0:** `feat(domain): remote-ready contracts`, Flutter only and test-first. It needs no tag. Candidates:
  - `GalleryItem` gains its local file URI. Without it, nothing can be uploaded.
  - An assisted account has no handle: C3 collects none. Make `ConnectedAccount.handle` nullable, or agree another rule with A in an issue (A's rows display it).
  - `maxVideoSizeBytes` set to 300,000,000 bytes (the v1 default, `docs/API.md` §6).
  - A push-token contract (for example `PushRepository.register(token)`), unless A keeps it inside the remote layer. Agree in an issue.

  No interface change is needed for OAuth, Google sign-in or purchases: each happens inside `connect`, `signInWithGoogle` and `purchase`.
- **Phase 1:** `docs(api)` for B's sections; `feat(be-platforms)`: the protocol (`authorization_url`, `exchange_code`, `refresh`, `revoke`, `publish`, `status`, `exists`, `edit`, `delete`, `stats`, `capabilities`), the capability and video-limit twins, the sandbox adapter and the registry.
- **Phase 2:**
  - **B1:** the sandbox reproduces every fake behaviour.
  - **B2:** upload sessions, signed parts, resume, complete with `ffprobe`, abort, cleanup.
  - **B3:** drafts, schedule (the check order in `docs/API.md` §4.6), reschedule, cancel, list and detail.
  - **B4:** Beat tick, locking, state machine, idempotent retry, assisted reminders, confirm and snooze, statistics refresh.
  - **B5:** edit everywhere; delete everywhere as a persisted job.
  - **B6:** caption suggestions behind the plan check.
  - **B7, after A2:** `RemotePostsRepository`, `RemoteMediaRepository` (Android's photo picker, with no media permission (#130); multipart upload with pause, resume and cancel), `RemoteCaptionSuggestionsRepository`, `Dependencies.remote`.
  - **Known v1 gap:** uploads run only while the app is open (spec F3 wants them to continue in the background). A follow-up slice adds this with A's Android setup.

## Seams between apps

| Seam | Provider | Consumer |
|---|---|---|
| `billing.services.entitlements_for`, `consume_post`, `release_post` | A | B (posts, captions) |
| `accounts.services.credentials_for`, the account rules | A | B (publishing) |
| `activity.services.record`, `notify` | A | B (publishing, posts) |
| `PlatformAdapter` OAuth methods, the registry | B | A (connect, reconnect) |
| `ApiClient`, `RefreshBus`, error mapping | A | B (remote repositories) |
| `Dependencies.remote`, the domain interfaces | B | A (`main.dart`, `AppRoot`) |
| Android manifest and permissions | A | B asks (gallery read, background upload) |

## v1 defaults

Listed in `docs/API.md` §6: one account per platform, 300,000,000-byte videos, the user's time zone for "this month", X on the sandbox only, template captions. The humans can change any of them before Phase 1.
