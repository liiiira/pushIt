# Architecture — pushIt MVP

## Layers

```
 UI (pages, views, widgets)      renders state, forwards user intent
        │ calls
 Cubits (features/*/presentation/cubit)   presentation state, orchestration
        │ calls
 Use cases and rules (lib/domain/rules, features/*/domain)   pure Dart business logic
        │ uses
 Repository interfaces (lib/domain/repositories)   contracts
        ▲ implemented by
 Fake repositories (lib/data/fake)   in-memory (tests, scenarios, DATA_SOURCE=fake)
 Remote repositories (lib/data/remote)   the Django REST API (DATA_SOURCE=remote, backend phase)
```

**Dependency rules:**
- `lib/domain` imports nothing from Flutter, `lib/data`, `lib/features` or `lib/app`.
- `lib/data` imports `lib/domain` (and `lib/core` for `Clock` and `AppFailure`) only.
- A feature imports `lib/domain`, `lib/core`, `lib/app/router/route_paths.dart`, and other features **only through their barrel** `features/<x>/<x>.dart`.
- Widgets never call repositories directly; only cubits do.

## Folder tree

```
lib/
  main.dart                            reads SCENARIO (dart-define), runs AppRoot
  app/                                 (A)
    app_root.dart                      AppRoot: one scenario's Dependencies + AppAccessNotifier + router; DevTools (scenario switch)
    app.dart                           MaterialApp.router, themes, l10n delegates, MultiRepositoryProvider
    app_repositories.dart              repositoryProvidersOf(Dependencies): one provider per interface + Clock
    router/
      route_paths.dart                 every path constant (all 54 screens): RoutePaths + RouteSegments
      app_redirect.dart                AppAccess + appRedirect(path, access), pure
      app_access_notifier.dart         AppAccessNotifier: live AppAccess from AppPreferences + AuthRepository
      app_router.dart                  buildAppRouter: composes <feature>_routes.dart; StatefulShellRoute (4 tabs)
      app_shell.dart                   bottom nav + centre create button + offline banner (top of the tab area)
      held_navigation.dart             HeldNavigation: keeps a navigation the access rules block (with its extra) and replays it once allowed
    connectivity/connectivity_cubit.dart   online or not, from ConnectivityRepository; drives the shell's banner
  core/                                (A)
    app_info.dart                      appVersion (pubspec.yaml's, through the build: a release edits pubspec.yaml only)
    clock.dart                         Clock interface, SystemClock, FixedClock (tests)
    cubit_subscriptions.dart           CubitSubscriptions mixin: a cubit's stream subscriptions, cancelled on close
    dev_tools.dart                     DevTools interface for the Developer menu, implemented in lib/app
    formatters.dart                    locale-free formatting: clip durations, initials
    preferences/app_preferences.dart   AppPreferences interface + SharedAppPreferences (theme mode, onboarding done)
    theme_mode/theme_mode_cubit.dart   ThemeModeCubit (System, Light, Dark), provided by PushItApp
    failures.dart                      sealed AppFailure
    view_status.dart                   enum ViewStatus { initial, loading, ready, empty, failure }
    l10n/
      arb/app_en.arb                   single template (keys prefixed by feature)
      generated/                       gen-l10n output (gitignored)
      l10n.dart                        context.l10n extension + appLocalizationsDelegates
      *_labels.dart, *_names.dart      shared phrasing on AppLocalizations: dates, numbers, prices, plan and platform names
    design_system/
      tokens/                          app_colors.dart (ThemeExtension), app_typography.dart (ThemeExtension),
                                       app_spacing.dart, app_radii.dart, app_sizes.dart, app_durations.dart
      theme/app_theme.dart             AppTheme.light(), AppTheme.dark(); context.colors, context.textStyles
      widgets/                         shared widgets (see "Shared widgets" below)
  domain/                              (B) pure Dart
    entities/   enums/   repositories/   rules/
  data/                                (B)
    dependencies.dart                  Dependencies (one final field per repository interface + Clock),
                                       Dependencies.fake({required Scenario scenario, required Clock clock})
    fake/
      scenario.dart                    enum Scenario { populated, firstUse, freeLimit, offline, error, slow }
      fixtures/                        sample data (the only place literal sample text is allowed)
      fake_*_repository.dart
  features/<feature>/                  (owner per docs/PLAN.md)
    <feature>.dart                     barrel: routes + anything other features may use
    <feature>_routes.dart              List<RouteBase> for this feature
    domain/                            feature use cases (pure Dart), e.g. build_dashboard.dart
    presentation/
      cubit/<name>_cubit.dart, <name>_state.dart (part of the cubit)
      pages/<name>_page.dart           creates the cubit (BlocProvider), no layout
      views/<name>_view.dart           layout, BlocBuilder/BlocListener
      widgets/                         feature-only widgets
test/                                  mirrors lib/
  helpers/helpers.dart (barrel), pump_app.dart, test_across_layouts.dart, fakes.dart,
          test_dependencies.dart (testNow, testDependencies({scenario}): B's fakes, no latency) (A)
  architecture/conventions.dart (rules), conventions_test.dart                         (A)
assets/
  fonts/                               Hanken Grotesk (OFL) + OFL.txt
  logos/                               Simple Icons SVGs (CC0): youtube, instagram, tiktok, facebook, threads, linkedin, bluesky, x
tool/check.sh                          local gate
.githooks/commit-msg                   no AI attribution + Conventional Commits
```

## Dependency injection

- `main.dart` reads `const String.fromEnvironment('SCENARIO', defaultValue: 'populated')`.
- It builds `Dependencies.fake(scenario: …, clock: const SystemClock())` (B's `lib/data/dependencies.dart`) and passes it to `PushItApp`.
- `PushItApp` exposes each repository through `MultiRepositoryProvider`. Pages read them with `context.read<XRepository>()` when creating their cubit.
- The debug-only Developer menu (`/settings/developer`) can switch the scenario at runtime.
  - `AppRoot` builds each scenario's `Dependencies`, `AppAccessNotifier` and router together. It rebuilds `PushItApp` under a new key, signed in again if the user was.
  - Features reach this through the `DevTools` interface in `lib/core/dev_tools.dart`. `PushItApp` provides it as `DevTools?` in debug builds, so features never import `lib/data`.
- **Backend phase:** `Dependencies.remote(...)` implements the same interfaces over `lib/data/remote` (see "Remote data layer" below). No cubit or widget changes.

## Remote data layer (backend phase)

The backend, its ownership and its phases are in `docs/BACKEND.md`, `docs/API.md` and `docs/PLAN.md` §Backend phase.

**Choosing the data source**
- `main.dart` reads `DATA_SOURCE` (`fake` by default, or `remote`) and `API_BASE_URL` as dart-defines.
- Other dart-defines, for `remote` builds:
  - `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_PROJECT_ID` (`lib/app/push/push_notifications.dart`): push. `tool/firebase_defines.sh` writes them to `secrets/firebase.json` for `--dart-define-from-file`. Without them there is no push.
  - `GOOGLE_SERVER_CLIENT_ID`: "Continue with Google".
  - `SANDBOX_PURCHASES=true` (`lib/data/dependencies.dart`): release builds buy plans with sandbox tokens too, for a server with `BILLING_SANDBOX` (the demo server). Debug builds always do.
- `remote` builds `Dependencies.remote(...)`.
- The scenario switcher in the Developer menu exists only with `fake`.

**`lib/data/remote/http/` (A)**
- `ApiClient` (dio): base URL, bearer token, one refresh on a 401, the error envelope mapped to `AppFailure` (`docs/API.md` §2)
- the token store (secure storage)
- JSON helpers: UTC to local times, milliseconds to `Duration`, enums by name
- `RefreshBus`: app foreground, push and reconnection signals (`refreshOnReconnect`: the connection came back). A repository that waits for the server (a post being published, a deletion running) polls on its own timer.
- a refresh refused by the server ends the session (`ApiClient.sessionEnded`); `watchUser` then emits `null`
- `RemoteCache<T>`: the cache behind a simple `watch…` stream. Watchers that start together share one fetch. A refresh after a change starts a new fetch, and an older answer never overwrites a newer one. It is emptied when another user signs in.
- **The phone keeps the last answers (I1)** in SQLite: the posts (`PostCache`), and the accounts, plan, usage and activity (`ValueCache`, through `RemoteCache`'s `kept`). They are the API's JSON, for the signed-in user.
  - A start without network shows them before the network answers, and instead of an error while there is none: Home opens offline.
  - When nobody is signed in, after a sign-out, a session the server ended, or a start without a session, everything kept is deleted.
- **Thumbnails are kept too** (`KeptFrameImage`, `lib/core/images/kept_frame_image.dart`): each video frame shown once is saved in `files/kept_frames`, so offline thumbnails are not grey.
  - The frames download over one shared `HttpClient`, and a download silent for 15 s fails, so the thumbnail is tried again.
  - `KeptDataCoordinator` (`lib/app`, through `KeptFrames`) keeps only the frames of the posts (`framesStillNeeded`); a frame no post shows goes once a day old. Whenever nobody is signed in, they all go, and a frame still downloading then is shown but not kept.

**Repositories**
- `lib/data/remote/<name>_repository.dart` (`RemoteXRepository`), each owned like its feature (`docs/PLAN.md`).
- A `watch…` stream is a cache that refreshes on the first listen, after each change, and on `RefreshBus` signals.
- `watchUser` never emits an error.
- `RemotePostsRepository` sends an `Idempotency-Key` with each request that creates a post or a draft, and keeps the key until an answer comes: trying again after a lost answer never makes a second one.

**On the device only**
- `ConnectivityRepository`: `DeviceConnectivityRepository` on `connectivity_plus`. Any network counts as online, and so does a state the device can't read: a lost API shows as a `NetworkFailure`.
- picking a video: Android's photo picker, with no media permission (#130). Closing it without choosing returns `null`.
- **Kept videos (`AssistedVideoRepository`, `KeptVideos`):** when an upload completes, the picked file is copied to `files/assisted_videos/<video id>.<ext>`, so assisted posting can hand the video to the platform's app without downloading it again.
  - `KeptDataCoordinator` (`lib/app`) keeps only what `videosStillNeeded` returns: drafts, and posts still scheduled or waiting for the creator. A copy no post needs goes once a day old.
  - Whenever nobody is signed in, every copy is deleted.
  - Best effort: without a copy, the creator picks the video from the gallery.
  - G3's link to the video: `openPage` opens it in the platform's app (`openLink` on the channel below), in its own task, else wherever Android opens links; `url_launcher` is only the last resort.
  - The hand-off: `open` sends the copy to the platform's app over the `app.pushit/assisted` channel (`MainActivity.kt`). That is an `ACTION_SEND` of a `content://` URI from `AssistedVideoProvider`, a FileProvider over `files/assisted_videos` only, to the first installed package of `platformAppPackages`, else to Android's share menu. Without a copy, or if Android refuses, it opens the platform's app through its launcher (`openApp` on the same channel), in its own task; only without the app does it open `platformHomeUri`, since the website would open in that app's web view, inside pushIt's task.
  - The manifest's `<queries>` lists `ACTION_SEND video/*` and each platform app's `<package>`, so Android 11 and later let the app see TikTok and the others. The packages are also in `platformAppPackages`; a test fails if the two lists differ.
  - TikTok mostly ignores the text sent with a video, so G2 still copies the caption to the clipboard.
- Google sign-in, Play Billing and the OAuth browser round trip. Each runs inside its repository method, then hands its token or code to the API.
- Closing the OAuth browser throws `CanceledFailure`. Cubits treat it as no failure: they stop and show nothing.
- Play Billing sits behind `PurchaseTokenSource`. Until Phase 3, debug builds use `SandboxPurchases` (`sandbox-…` tokens, accepted only by a server with `BILLING_SANDBOX`), and release builds use `PurchasesUnavailable`.
- `watchUser` gives each caller its own stream. A repository with several caches shares one with `asBroadcastStream`.
- **Push** sits behind `PushMessages`: Firebase Cloud Messaging with a Firebase project (Phase 3), `PushUnavailable` until then. `PushCoordinator` (`lib/app/push`):
  - registers the device token at each sign-in, and a new token while signed in
  - signals `RefreshBus` (`pushed`) on any push
  - opens a tapped push's screen, including the one that launched the app (`docs/API.md` §4.4, Push)
- **`openFromOutside`:** a push tap and a held navigation both use it. A tab root is gone to; any other screen is pushed over the current one.

## Navigation

- `go_router`, built in `app_router.dart` by Agent A.
- A `StatefulShellRoute` holds 4 branches: Home `/home`, Calendar `/calendar`, Library `/library`, Accounts `/accounts`. `FadeThroughBranches` (`tab_transitions.dart`) shows them: the chosen tab fades through the last, each keeps its state, and hidden ones stay offstage.
- Pages come and go with `AppPageTransitionsBuilder`, set in the theme for every platform (docs/DESIGN_TOKENS.md, Motion).
- The centre create button pushes `/compose` on the root navigator (full screen, no bottom nav).
- Redirects:
  - `/` → `/splash`
  - sign-in state not known yet (launch) → `/splash`; once known, `/splash` → onboarding, sign-in or home
  - not onboarded → `/onboarding`
  - signed out → `/sign-in`
- Bottom sheets and dialogs are not routes. They are opened with the shared `showAppBottomSheet` / `showAppDialog` from the page that owns them.
- Route paths live in `route_paths.dart` only.
  - Navigate with `RoutePaths` and its helpers, e.g. `context.go(RoutePaths.libraryPostFor(id))`, never with string literals.
  - Nested `GoRoute`s declare their relative path with `RouteSegments`.
- **Feature routes:** `<feature>_routes.dart` exposes a function that returns `List<RouteBase>`, e.g. `libraryRoutes(...)`. Each route builds its screen's real page.
- **Full-screen sub-routes of a tab:** in the designs, only the four tab roots show the bottom nav. Every sub-route of a tab (B3, C2, C4, F3–F7) sets `parentNavigatorKey: rootNavigatorKey`, including grandchildren. `app_router.dart` passes the key in, e.g. `libraryRoutes(rootNavigatorKey: …)`.
- **Cross-feature nesting** is composed in `app_router.dart` through a `children` parameter, so features never import each other for routing:
  - activity under `/home`: `homeRoutes(children: activityRoutes(...))`
  - plans and the Developer menu under `/settings`
- **Redirects** are the pure function `appRedirect(path, AppAccess)` in `app_redirect.dart`. The router re-runs it whenever its `AppAccess` listenable changes.
  - `main.dart` passes an `AppAccessNotifier`. It reads the onboarded flag (`AppPreferences.watchOnboarded`) and the user (`AuthRepository.watchUser`).
  - It starts as `AppAccess.unknown` and becomes known on the first auth event. An auth error counts as signed out.
  - The splash (A1) holds no logic. It shows while the access is unknown, and the redirect then leads away from it.
  - The dev routes are never redirected.
  - Verify email is reachable only while signed in, and leads home once the email is verified (on the API, from the emailed link). Where the redirect sent a new account, its back arrow signs out, so the redirect then leads to sign-in.
  - While the email is not verified, Home shows "Your email is not verified yet · Verify" (`_VerifyEmailRow`, `home_view.dart`). Verify pushes A7 on top of Home: there Send again is ready at once (nothing was just sent) and the back arrow goes back to Home.
  - While the email is not verified, the signed-out auth screens lead to `/verify-email` instead of home. The rest of the app is not gated: the fake has no way to verify an email.
- Debug-only routes (`/settings/developer`, `/dev/components`) are registered under `kDebugMode`.

## Shared widgets (A, `lib/core/design_system/widgets`)

| Area | Widgets |
|---|---|
| Bars and navigation | `AppTopBar` (title, back, close; trailing slot), `AppBottomNav` (4 tabs + centre create), `BottomActionBar` (a page's footer actions: screen margin, `xs` above, `md` above the gesture inset), `FooterPageBody` (a scrolling `pageBody` over a `BottomActionBar`) |
| Buttons | `PrimaryButton`, `SecondaryButton`, `TextActionButton` (full 56, small 40) |
| Platforms and media | `PlatformLogo` (8 platforms × selected or unselected × 48 or 28), `VideoThumbnail` (9:16, duration, play icon, selected ring) |
| Containers and rows | `AppCard`, `AppListRow` (leading, title, subtitle, trailing) |
| Inputs | `AppSwitch`, `AppCheckbox`, `AppRadio`, `AppSegmentedControl`, `AppTextField` (single and multiline), `AppControlTile` (checkbox or radio with its label, 48 dp target) |
| Overlays | `showAppBottomSheet`, `showAppDialog` |
| States | `EmptyStateView`, `ErrorStateView` (I3), `OfflineBanner` (I1), `SkeletonList` (I2), `InlineError` (under a field or a form) |
| Display | `AppProgressBar`, `StatTile`, `PageIndicator`, `InitialsAvatar` |

A debug-only gallery at `/dev/components` shows every widget in both themes.

## Scenarios (B, `lib/data/fake/scenario.dart`)

| Scenario | Data | Screens it reveals |
|---|---|---|
| `populated` (default) | Pro plan, 4 of 10 accounts, posts and drafts from the designs | Most screens |
| `firstUse` | Signed in, no accounts, no posts | B2, F2, E3, empty states |
| `freeLimit` | Free, 3 of 3 accounts, 10 of 10 videos this month | H1 usage bar, H3, C6 |
| `offline` | Connectivity `false`, cached data | I1 |
| `error` | List loads throw `NetworkFailure` | I3 |
| `slow` | 2 s latency | I2 |

The fake auth starts signed out, so a fresh run shows A1 → onboarding → sign in. The Developer menu offers "skip to signed in".
