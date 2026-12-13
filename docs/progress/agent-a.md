# Progress — Agent A

One line per merged PR: `YYYY-MM-DD · #PR · what was merged · decisions or deviations`.


2026-11-28 · #1 · Phase 0 foundation: scaffold, dependencies, lints, l10n, core types, router with every route stubbed, test helpers, architecture checks, local gate and CI · Decisions:
- `material_ui` replaces the deprecated `flutter/material`. `MaterialApp` uses `appLocalizationsDelegates`, not gen-l10n's legacy list.
- Icons come from `lucide_icons_flutter`.
- Hanken Grotesk is bundled as the variable font only, so Phase 1 sets `fontVariations: wght` on every style.
- Dart 3.14 `const new()` constructors (very_good_analysis 11).
- §8 checks extended:
  - check 1 also covers `flutter_*`, `material_ui`, `cupertino_ui` and `dart:ui`
  - check 2 also covers `Color.fromARGB` / `fromRGBO`
- Tab sub-routes are full screen (`parentNavigatorKey: root`).
- Cross-feature nesting (activity under home; plans and developer under settings) is composed in `app_router.dart`.
- Deviation: `/settings/appearance` is available in every build (SCREENS.md updated); only the Developer menu and `/dev/components` are debug-only.
2026-11-28 · #2 · Design tokens and themes: `AppColors`/`AppTypography` ThemeExtensions, spacing, radii, sizes, durations, `AppTheme.light()/dark()`, `context.colors`/`context.textStyles` · Decisions:
- Every Material surface slot maps to `surface`; tint and shadow use `AppColors.transparent`; elevation 0.
- `error` maps to `text` (greys only).
- `context.colors` falls back to the tokens of the theme brightness outside an `AppTheme`.
- `themeMode: light` until the theme-mode cubit lands.
- Extra tokens beyond DESIGN_TOKENS.md:
  - `AppSpacing.screenMargin`/`cardPadding`
  - `AppSizes.ringWidth`, `galleryColumns`/`galleryGap`, `platformGlyph*`
  - `AppDurations.fakeLatencySlow`
2026-11-28 · #3 · Shared widgets, part 1, plus the `/dev/components` gallery · Widgets: `PrimaryButton`, `SecondaryButton`, `TextActionButton` (`AppButtonSize.full` 56 / `small` 40, 48 dp tap target), `AppTopBar`, `AppCard`, `AppListRow` · Decisions:
- Disabled primary buttons are `block` with `sub` text.
- Small text actions have no side padding, so they align with the text around them.
- `AppListRow` caps its value/trailing group at 60% of the width.
- The gallery has no cubit (stateless), so `ComponentsPage` holds its layout.
2026-11-28 · #5 · Shared widgets, part 2 (inputs): `AppSwitch`, `AppCheckbox`, `AppRadio<T>`, `AppSegmentedControl<T>`, `AppTextField`; `AppListRow.padding` · Decisions:
- A null `groupValue` on a radio means "not chosen yet" (D7 privacy).
- Text-field errors add a `text` outline plus an icon and message, never colour alone.
- Disabled controls use `sub`/`line`.
- New tokens: `AppRadii.checkbox` 6 and `AppSizes.radioDot` 12, also added to DESIGN_TOKENS.md.
2026-11-28 · #6 · Shared widgets, part 3: `PlatformLogo` (uses B's `PlatformId`), `VideoThumbnail`, `InitialsAvatar`, `AppProgressBar`, `StatTile`, `PageIndicator`; `formatClipDuration`/`initialsOf`; `l10n.platformName` · Decisions:
- `lib/core` imports `lib/domain` for `PlatformId`. This is not a file-level cycle, and the docs require logos for the 8 platforms.
- Lucide has no solid play icon, so the play triangle is painted.
- New tokens: `selectionRingWidth` 2.5 and `pageDot` 8 / 24, also added to DESIGN_TOKENS.md.
2026-11-28 · #8 · Shared widgets, part 4: `showAppBottomSheet`, `showAppDialog` (`AppDialogAction`), `EmptyStateView`, `ErrorStateView` (I3), `OfflineBanner` (I1), `SkeletonList` (I2) · Decisions:
- Dialogs take declarative actions that pop with a value, so callers never handle the dialog's context.
- `ErrorStateView` falls back to a generic message.
- The skeletons are static (no shimmer, since gradients are not allowed).
- New tokens: `iconLarge` 32 and `sheetHandle` 40 × 4, also added to DESIGN_TOKENS.md.
2026-11-28 · #10 · App wiring: `main` builds B's `Dependencies.fake` for the `SCENARIO` define; `PushItApp(dependencies:)` provides every repository interface and `Clock` (`repositoryProvidersOf`); test helper `testDependencies({scenario})` at `testNow` with no latency · Decision: `AppAccess` stays a fixed signed-out value until the splash and auth screens (Phase 2) feed it from preferences and `AuthRepository`.
2026-11-28 · #11 · Theme mode: `AppPreferences` (`SharedAppPreferences`, theme mode and onboarded flag), `ThemeModeCubit`, provided by `PushItApp` · Decisions:
- The default mode is light (Fog), not system.
- Deviation from ARCHITECTURE.md: both live in `lib/core/` instead of `lib/app/`, so features (Appearance, onboarding, splash) can use them. The doc is updated.
2026-11-28 · #13 · App shell: `AppBottomNav` (4 tabs plus a centre create button that pushes `/compose`), `ConnectivityCubit`, and the `OfflineBanner` in the shell while offline · Deviations and decisions:
- The nav background is `bg`, as on the PDF, not `surface` as DESIGN_TOKENS.md said; the doc is updated.
- The offline banner sits at the top of the tab area (shell), not under the page title as on the PDF, so it works on every tab with no per-page code. SCREENS.md and ARCHITECTURE.md are updated.
- There is no active-tab indicator (the PDF has none): the current tab is `text`, the others `sub`.
- Phase 1 (A) is complete with this PR.
2026-11-28 · #15 · Router test checks each route's path, and that any `PlaceholderPage` still shown names the expected screen; it pumps `PushItApp` · Decision: real pages replace placeholders in `*_routes.dart` without touching the router test (unblocks B, issue #9).
2026-11-28 · #16 · `AppSegmentedControl` keeps labels whole (issue #9, F1 at 412 dp) · Decisions:
- Label padding is 4 dp.
- Widths come from `segmentWidths` (pure): an even split when every label fits; otherwise long labels get their natural width and the rest share what is left.
- Segments keep a 48 dp floor.
- Deviation: when nothing fits (360 dp at text scale 1.3), the labels scale down together (`FittedBox`) rather than being cut.
2026-11-28 · #18 · C5 exported: `showReconnectDialog({context, account, risk})` → `bool`; `reconnectRiskOf(account, posts, now:)` → `ReconnectRisk`; shared `context.dayAndTimeLabel` ("today, 19:00", `commonWhen…` keys) · Decisions:
- The dialog never reconnects; the caller's cubit does.
- The message follows the account health (signed out, expiring at a time, or soon). The at-risk sentence is added only when posts are at risk, so F4 can call it with no risk.
- The dialog reads `Clock` from context, like B's library views.
- `date_labels.dart` is not exported from `l10n.dart`, to avoid clashing with library's `whenLabel`. The comma in "today, 19:00" follows C5, while F1 has none.
2026-11-28 · #19 · H3 exported: `showLimitReachedSheet({context, plan, usage})` → `LimitReachedChoice` (`seePlans`, `saveDraft`, `dismissed`); `l10n.planName(tier)`; `context.usdLabel` ("$6") · Decisions:
- `LimitReachedFailure` carries no data, so the composer passes the plan and usage.
- The upgrade offered is always Pro (`proPlan`), the cheapest plan with no monthly limit.
2026-11-28 · #22 · A1 splash, and a live `AppAccess`: `AppAccessNotifier` (from `AppPreferences.watchOnboarded` and `AuthRepository.watchUser`), wired in `main.dart` · Decisions and deviations:
- `AppAccess.unknown` until the first auth event. Every route but the dev ones goes to `/splash` meanwhile; once known, `/splash` redirects to onboarding, sign-in or home.
- The splash has no cubit and does not "decide", as SCREENS.md said: the redirect does, so nothing races the router. ARCHITECTURE.md and SCREENS.md are updated.
- An auth error counts as signed out, so the splash never hangs.
- `AppAccess.isEmailVerified`: a signed-in user who has not verified their email is sent from sign-in, register and reset to `/verify-email`, not home. The app is not gated on it, because `AuthRepository` has no way to verify, so the fake would be stuck.
2026-11-28 · #24 · A2–A4 onboarding pager: `OnboardingCubit` (page, Next, Skip), `OnboardingView` (Skip on top, `PageView` of `OnboardingSlide`s, Next / "Connect an account" pinned at the bottom) · Decisions:
- Finishing (Skip, or Connect on A4) only calls `AppPreferences.setOnboarded()`. The `AppAccessNotifier` sees it and the redirect moves to sign-in, so the view never navigates. An app test covers onboarding → Skip → sign-in.
- "Connect an account" goes to sign-in, like Skip: a signed-out user cannot connect an account yet.
- The page dots sit inside each page (between the card and the title, as on the PDF), so they slide with the page.
- Icons: Lucide `layers2`, `power`, `galleryVerticalEnd`.
- New tokens: `AppSizes.illustrationIcon` 48 and `illustrationAspectRatio` 364 / 330, also added to DESIGN_TOKENS.md. The card uses the `sheet` radius (28).
2026-11-28 · #27 · A5 sign in and A6 create account: `SignInCubit`, `RegisterCubit`, pure validators (`validateEmail`, `validatePassword`, `validateNewPassword` with `minPasswordLength` 8, `validateName`), the shared `AuthFormLayout`, and a design-system `InlineError` (now also used by `AppTextField` and shown in the gallery) · Decisions:
- Success needs no state: the redirect (#22) moves `/sign-in` to home and `/register` to verify email. Cubits check `isClosed` after each call.
- Errors show after the first try, then live as the user types.
- The sign-in password is only required, since older accounts may be shorter; 8 characters applies to new accounts.
- `ValidationFailure` reads "That email and password do not match." (A5) or "could not be created" (A6). The fakes never fail a write, so this is covered by mock tests only.
- Sign-in and register switch with `go`; "Forgot password?" uses `push`, so A8 can pop.
- A6's terms box starts unticked (the PDF shows it ticked) and asks with an `InlineError`. Google needs no terms box.
- A6's subtitle takes its numbers from `freePlan`.
- App tests: sign in → home, Google → home, create account → verify email.
2026-11-28 · #29 · A7 verify email and A8 reset password: `VerifyEmailCubit` (user's email, 60 s resend countdown), `ResetPasswordCubit` (form, then a "sent" state), and `AuthFormLayout` with an optional icon badge · Decisions and deviations:
- `/verify-email` is now reachable only while signed in (it needs an account). A7's back arrow signs out, so the redirect leads to sign-in. A7 is reached by redirect, so there was nothing to pop, and the fake can never verify.
- "Open email app" uses `url_launcher` with `mailto:`, as the library does for links. Android has no link to the inbox itself; opening it would need a new intent plugin.
- The countdown is driven by an injected one-second tick, not `Clock`, so tests can advance it. `resendCooldown` is 60 s, and it starts at once because A6 just sent the link.
- Deviation: "Send again in 0:42" is a disabled `TextActionButton` (`sub`), where the PDF shows `text`, so the disabled state stays visible.
- A8 has no "sent" design. After sending, it reuses A7's look ("Check your email", where the link went, Open email app, Back to sign in). Back pops to A5, or goes there if A8 was opened directly.
- New token: `AppSizes.iconCircle` 64, also added to DESIGN_TOKENS.md.
2026-11-28 · #33 · Home logic: `BuildDashboard` (pure) and `HomeCubit`; the view follows in the next PR · Decisions:
- `BuildDashboard`:
  - First use means no post yet (drafts don't count).
  - The next post is the earliest target still scheduled at or after now. The countdown rounds up to the minute (never "0 min") and shows days past 24 h.
  - The last 7 days add up the targets published in the 7 days up to now; this matches B's fixtures (12 480 / 1 932 / 214). It is `null` on plans without statistics, following B's `PostDetailCubit` rule.
  - Only signed-out accounts raise a reconnect alert, with `reconnectRiskOf`.
- `HomeCubit` combines posts, accounts and plan by hand (no `rxdart`) and recomputes on a per-minute tick. Retry re-listens to everything.
- A router test checks that pushing a route of another tab from Home and popping returns to Home, so B1's card and B2's button can `push`.
2026-11-28 · #34 · B1 home and B2 first use, the view: the header (wordmark; bell → B3; avatar → H1), the next post (time, countdown, card → F3), "needs reconnecting · Fix" (C5, then reconnect), the last 7 days, and B2's steps card. Adds a shared `context.groupedNumber` · Decisions:
- Numbers use the locale's grouping ("12,480", as in the library), not the PDF's thin space.
- B2's steps are read-only rows (checked or not, no tap action), not `AppCheckbox`, which would look disabled. The button offers the next step (connect an account, then schedule a video).
- The last-7-days block is hidden on plans without statistics.
- Loading shows `SkeletonList` (I2), a failure shows `ErrorStateView` with retry (I3), and a failed reconnect shows a snack bar.
2026-11-28 · #35 · B3 activity: `GroupActivityByDay` (pure: today, yesterday, earlier, newest first), `ActivityCubit` (activity and posts combined; retry), `ActivityView` and `ActivityRow`, plus empty, loading and error states · Decisions and deviations:
- `ActivityItem` has no failure reason, so the cubit joins it with the posts: a failed item shows its target's reason ("Session expired · 13:31"), and Retry shows only while that target is still failed. After a retry, the posts stream hides it.
- Rows older than yesterday show the date with the time ("Mon 9 Nov, 12:02").
- Rows are not tappable (the PDF has no chevrons); only Retry acts.
- `activityRetention` (30 days) lives in `features/activity/domain` for the footer.
- Deviation: row titles use `AppListRow`'s regular weight; the PDF looks semibold.
2026-11-28 · #36 · C1 accounts: `AccountsCubit` (accounts, posts for the reconnect risk, and the plan limit), `AccountsView`, `AccountRow`, and the pure `accountDisplayName` / `canReconnect`, plus empty, loading and error states · Decisions:
- Channels and Pages go by their name ("Lyes makes"), other accounts by their handle ("@lyes.makes"), as on the PDF.
- Reconnect shows when the sign-in has run out ("Session expired") or is about to ("Expires soon"). It opens C5 with the account's risk, then reconnects.
- A failure loading posts or the plan only leaves the risk or the "4 of 10" out; only an accounts failure shows I3.
- Rows push C4; "Add account" pushes C2. An empty state (not designed) offers "Add account".
2026-11-28 · #37 · C2 add account, C3 connect (choose mode) and C6 X on paid plans: `AddAccountCubit`, `AddAccountView`, `showConnectModeSheet` (C3) and `showXPaidSheet` (C6) · Decisions:
- The platforms follow C2's order (YouTube, Instagram, Facebook, TikTok, Threads, LinkedIn, Bluesky, X), not the enum's.
- X is locked (lock icon, "Pro and Studio plans") when the plan lacks it (`capabilityOf(x).requiresPaidPlan && !plan.hasX`). Tapping it opens C6; See plans pushes H2.
- C3 starts on "Sign in". Its text follows the capability: "posts for you at the time you choose" where publishing is automatic, "once {platform} has approved the app" where it is assisted for now. The sheet holds the radio choice itself (no cubit for one pair).
- Once connected, C2 pops back to C1.
- At the plan's account limit (`LimitReachedFailure`), a snack bar says "Your Free plan connects up to 3 accounts." with See plans. This state is not designed.
2026-11-28 · #38 · C4 account detail: `AccountDetailCubit` (the account from `watchAccounts`, its reconnect risk, reconnect, disconnect, reload), `AccountDetailView`, and the pure `signInDaysLeft`. C1–C6 are done · Decisions and deviations:
- Rows:
  - Mode.
  - Health.
  - Sign-in expires: "in N days" rounded up, "Expired", "No sign-in" for assisted accounts without a date, or "Not known".
  - Delete from pushIt: the platform's delete method.
  - Statistics: "Available" in automatic mode, otherwise "Not available yet".
- Data wins over the PDF: Instagram's fixture account has no sign-in, so it reads "No sign-in", not "in 52 days".
- The "Assisted until {platform} approves pushIt" note shows only where the platform's publishing is still assisted (Instagram, TikTok).
- Reconnect opens C5 first only when the sign-in has run out or is about to; otherwise it refreshes the sign-in at once.
- Disconnect asks first ("Disconnect YouTube?", "Disconnect" or "Keep"), then pops back to C1.
- An unknown or disconnected account shows "This account is no longer connected." (not designed).
2026-11-28 · #39 · H1 settings and H7 delete account: `SettingsCubit` (user, plan, usage; sign out and delete), `SettingsView`, `PlanCard`, the `UsageSummary` use case (exported from the plans barrel), and `appVersion` in core (a test checks it against pubspec) · Decisions and deviations:
- Usage reads "7 of 10 videos this month · 3 of 3 accounts", or "Unlimited videos · 4 of 10 accounts" on plans without a monthly limit. In that case the bar follows the accounts.
- The Appearance row (a planned deviation) shows the current mode. Its page is still a placeholder until the next PR.
- In debug builds only, a Developer row opens the Developer menu.
- Help has no screen in the MVP: it shows "Help is coming soon." (not designed).
- Signing out and deleting rely on the redirect to reach sign-in. H7 confirms with "Delete account" or "Keep account".
- The footer shows the real version ("pushIt 0.1.0"), not the PDF's 1.0.0.
2026-11-28 · #41 · H4 notification settings and the Appearance page: `NotificationSettingsCubit` (load, optimistic save per switch, reload), `NotificationSetting` (the five switches over `NotificationPreferences`), `NotificationSettingsView`, and `AppearancePage` on the app's `ThemeModeCubit` · Decisions:
- A switch shows its change at once and goes back if saving fails (with a snack bar). The whole row toggles it, and the switch keeps its own semantics.
- Appearance (the planned deviation) offers System, Light and Dark as radios, with "Light (Fog) is the default. System follows your phone." It needs no cubit of its own; the choice persists through `AppPreferences`.
2026-11-28 · #42 · H2 plans: `PlansCubit` (plans, period, current plan, fake purchase), `PlansView`, `PlanOptionCard`, and the pure `planHighlights` · Decisions:
- Yearly is selected first, as on the PDF.
- Each card lists Free's limits, then what each paid plan adds over the one below it (Studio: "Up to 30 accounts", "Several brands"). The "Several brands" line comes from the tier, since `Plan` has no field for it.
- The current plan reads "Your current plan". The next plan up gets a primary "Choose …" and higher ones a secondary one. Plans below the current one get no button: the footer says to cancel in Google Play.
- A purchase calls `SubscriptionRepository.purchase(tier, period)` and confirms with "You are on Pro now." The card then becomes current through the subscription stream.
2026-11-28 · #45 · H5 invite and H6 feedback: `InviteCubit` (the referral code and what it earned), `InvitePage`, `FeedbackCubit` (kind, message, device details, send) and `FeedbackPage`. H1–H7 are done · Decisions and deviations:
- Deviation: Share invite copies an invite message ("Join me on pushIt with my code …") to the clipboard, and Copy code copies the code. The system share sheet would need a new dependency (`share_plus`) and its own `build(deps)` PR. Each copy replaces the previous snack bar.
- H6 starts on Problem with device details on. The field's label and hint follow the kind ("What happened", "Your idea", "Your message").
- An empty message asks for "a few words" after a try. Once sent, H6 thanks the user and closes.
2026-11-28 · #46 · B3 Retry reconnects first when the sign-in ran out (issue #43, as F4 does) · Decisions:
- `ActivityCubit` also follows `watchAccounts`, and keeps the whole failed `PostTarget`.
- A target that failed with `signInExpired` opens C5 for its account (no risk: the post already failed). Reconnect calls `AccountsRepository.reconnect` and then `retry`. Other failures retry at once.
2026-11-28 · #47 · Developer menu: `DevTools` (core interface), `AppRoot` (lib/app: one scenario's fakes, access and router, rebuilt on a switch), `DeveloperPage` and `DeveloperCubit`, and a debug-only "Developer menu" link on A5. Every screen is now built: no `PlaceholderPage` is left in any route · Decisions:
- `main.dart` runs `AppRoot`. A scenario switch rebuilds `PushItApp` under a new key, signed in again if the user was. The old router and notifier are disposed after the frame.
- Simulate an assisted reminder calls `FakePostsRepository.triggerAssistedReminder(behindTheDesk, instagram)` (B's hook), then pushes G2 as tapping G1 would. The real notification is still issue #31.
- Skip to signed in stores the onboarding as done, signs in with the fake Google account, then goes home. It is reachable from A5's debug-only link, since a signed-out user can't reach Settings.
- Scenario names show as their code names (`populated`, `firstUse`, …), since the menu is debug-only.
2026-11-28 · #48 · build(deps): `flutter_local_notifications` ^23.0.4 for G1 (issue #31) · Decisions:
- Android setup:
  - `POST_NOTIFICATIONS` permission (Android 13+).
  - Core library desugaring (`desugar_jdk_libs` 2.1.4).
  - `compileSdk = 37`, which the plugin needs (Flutter's default is 36).
- No receivers: G1 is shown at once, not scheduled.
- `flutter build apk --debug` builds.
- As B offered on #31, B writes the listener and notification code in `features/assisted`.

2026-11-28 · #50 · test(qa): sweep every Agent A screen and run the A1 → B1 flow (Phase 3) · Decisions:
- `test/app/qa_sweep_test.dart` drives A1–A8, B1–B3, C1–C6 and H1–H7 through the real router, shell and fakes: 6 scenarios × 360/412 dp × light/dark × text scale 1.0/1.3 (48 cells). Each step checks the landing path, no exception or overflow, and no placeholder.
- I1 on the four tabs offline; I2 on the seven pages that wait for data, with the real 2 s latency; I3 only on the list-load pages (B1, B3, C1, C4), because `error` fails list loads only (ARCHITECTURE §Scenarios). H2, H4 and H5's error views stay covered by their view tests.
- C3, C5 and C6 open from their real taps, H7 from its H1 row. H3 opens directly in the sweep; its trigger is B's composer.
- `test/app/prototype_flow_test.dart` runs A1 → A2–A4 → A5 → A8 → A6 → A7 → A5 → B1 on `AppRoot`. The fake cannot verify an email, so A7 leaves by its back arrow.
- No defects found.

2026-11-28 · #52 · docs(readme): setup, scenarios, developer menu, checks and the release build (Phase 3) · Decisions:
- `flutter build apk --release` builds with no Android changes: one APK for all ABIs, 57.4 MB, signed with the debug key as in Flutter's template.
- The README lists only commands that were run on this machine.

2026-11-28 · #53 · feat(app): show assisted reminders as G1 notifications (B's hook from #31) · Decisions:
- `MaterialApp.router`'s `builder:` wraps the app in B's `AssistedReminderListener`.
- `PushItApp.notifications` is optional and injectable for tests. When it is null, the device's notifications are used.
- The Developer menu still opens G2 after firing the reminder. G2 then stays reachable when notifications are denied or turned off in H4, and G1 still shows in the shade.

2026-11-29 · #57 · fix(router): a navigation that the access rules block opens once they allow it (#55, step 7) · Decisions:
- `HeldNavigation` (`lib/app/router/`) wraps the top-level redirect to remember a new navigation to an app screen that the redirects block. Once the user is on an app screen that allows it, it pushes it with its `extra`. A G1 tap that starts the app now ends on G2 over Home, after sign-in or straight after the splash.
- Deviation from the `?from=` query proposed on #55: go_router drops `extra` on a redirect, which would lose G2's ticked steps.
- Not `onEnter`: go_router 18 then resolves every navigation asynchronously, so the first frame at launch would be blank (the prototype flow test caught it).
- Not held: a redirect re-running on the current screen, or on its base under pushed screens, and any entry screen (splash, onboarding, auth). Signing out from Settings and back in still lands on Home.
- `test/app/cold_start_reminder_test.dart` runs step 7 on the real app: signed out, a launch response from G1, then Continue with Google, then G2 with the caption ticked and copied. It failed before the fix.

2026-11-29 · #59 · fix(android): name the app pushIt (#55) · Decisions:
- Android showed "pushit" in the launcher, the notification permission prompt and on G1. `android:label` is now "pushIt", and `test/app/android_manifest_test.dart` checks it.
- The launcher icon is still Flutter's default. The repo and the docs have no pushIt app icon, so it waits for a design asset.
2026-11-29 · #61 · refactor(core): AppFailure.from (#60, A1) · Decisions:
- `AppFailure.from(error)` replaces the `error is AppFailure ? error : UnknownFailure(error)` ternary. A's 4 cubits use it; #60 asks B to switch its 13.
2026-11-29 · #63 · refactor(design): BottomActionBar (#60, A2) · Decisions:
- `BottomActionBar` is the footer that holds a page's actions. It wraps its content in `SafeArea(top: false)` with padding: screen margin on both sides, `xs` above and `md` below, above the gesture inset. It is in the gallery.
- B's 12 views used this spacing. A's 3 pages (C4, H5, H6) used `xl` below, outside the safe area, and now use the bar, so they sit 8 dp lower.
  - The PDF backs `md`: H6's button ends about 32 dp above the frame's bottom edge, gesture handle included.
- The scrolling body above the footer is not part of the bar, because that would make it a page scaffold.
- `docs/ARCHITECTURE.md` now lists `held_navigation`, `app_info`, `dev_tools`, `formatters`, the shared l10n helpers, `AppControlTile` and `InlineError`. It no longer says that routes start as `PlaceholderPage`.
2026-11-29 · #67 · refactor(core): CubitSubscriptions (#60, A4) · Decisions:
- The `CubitSubscriptions` mixin (`lib/core/cubit_subscriptions.dart`) owns a cubit's subscriptions:
  - `addSubscriptions` stores them.
  - `cancelSubscriptions` cancels them without waiting, before a retry or after a failure.
  - `close` waits for every cancellation.
- It replaces the hand-written list, `_cancel` and `close` code in the accounts, account detail, activity, home and settings cubits. Home still cancels its long-lived user subscription itself.
- Failure emission stays in each cubit, because it depends on that state's `copyWith`. #60 offers the mixin to B for `post_detail_cubit` and `composer_cubit`.
2026-11-29 · #68 · refactor(auth): EmailField and PasswordField (#60) · Decisions:
- A5, A6 and A8 each built their email field, and A5 and A6 their password field, from the same `AppTextField` settings. `EmailField` and `PasswordField` in `auth/presentation/widgets/auth_fields.dart` now hold those settings: label, keyboard, autofill, error wording, and `isNew` for A6's hint and new-password autofill.
- The widgets that `primary_button`, `secondary_button` and `text_action_button` share are already factored into `appButtonStyle` and `AppButtonLabel`. The remaining likeness is field declarations, so they stay as they are.
- The gallery's copy of the shell's 4 nav items also stays. It is a standalone sample, and sharing the list would tie the dev page to `lib/app`.
2026-11-29 · #69 · refactor(design): AppSpacing.pageBody (#60) · Decisions:
- 16 scrolling page bodies (6 of A's, 10 of B's) spelled out `EdgeInsets.fromLTRB(screenMargin, md, screenMargin, xl)`. `AppSpacing.pageBody` names it. A's 6 use it, and #60 lists B's 10.
- `DESIGN_TOKENS.md` describes it and `BottomActionBar`. The other padding combinations appear too rarely to name.
2026-11-29 · #70 · refactor(design): remove PlaceholderPage (#60, A3) · Decisions:
- No route has used `PlaceholderPage` since #47. Now that B's sweep has stopped checking for it (#62), the widget, its test and the `commonPlaceholderBody` key are gone.
- The router test still checks every path. Its placeholder branch is gone, along with A's QA sweep check and the line about it in `docs/ARCHITECTURE.md`.
2026-11-29 · #73 · docs(domain): match lib/domain (#60) · Decisions:
- A check of `docs/DOMAIN.md` against `lib/domain` found the 11 repositories and every entity's fields in step, with three exceptions, now fixed:
  - `ConnectedAccount.signInExpiresAt` is nullable.
  - `PostTarget.accountId` and `PostTarget.scheduledAt` are nullable.
  - The `TargetFailureReason` enum was missing.
2026-11-29 · #75 · fix: review findings in A's features (#60) · Decisions:
- A medium-depth code review of A's paths found these, each fixed after a failing test:
  - **C4:** a failed Reconnect said "Could not disconnect". The state now records `failedAction`, and the snackbar names the action that failed.
  - **H4:** a failed save put back the whole snapshot from before it, undoing switches changed and saved meanwhile. Now only that switch goes back.
    - #76 makes the saves run one at a time, so the repository also ends up with what the screen shows.
  - **13 catch blocks:**
    - They caught only `AppFailure`, so any other error left a screen stuck: `buying`, `isSending` or `isSubmitting` stayed set.
    - They now use `on Object catch` with `AppFailure.from`, as B's cubits and CONVENTIONS §2 do.
  - **Home, H1 and A7:** their `watchUser()` listeners had no `onError`. An error on that stream now leaves the name empty.
- **Checked, but not reproducible with the fakes:** C4 flashing "account gone" while disconnecting. The disconnect completes before the stream drops the account. A test now guards it.
- **Left as known nits:**
  - A failed onboarding or theme preference write is not caught. SharedPreferences writes are not expected to fail.
  - Home's minute ticks were not aligned to whole minutes. #77 fixes this.
2026-11-29 · #76 · fix(settings): H4 saves one at a time (#60) · Decisions:
- Rolling back only the failed switch (#75) still left the repository out of step: an overlapping whole-object save could land with the stale value.
  - Saves now run one at a time, chained on the previous save.
  - Each one sends `state.preferences` as it goes out.
  - The test checks that the last saved value equals what the screen shows.
- Footer spacing: the PDF frame's gesture inset is about 20 dp, measured from B1, where the 40 dp create button sits centred in the 64 dp nav, 31.7 dp above the frame's edge. H6's button therefore sits about 12 dp above the inset, so `BottomActionBar`'s `md` (16) is the closest token, and `xl` (24) would be 12 dp off.
2026-11-29 · #77 · fix(home): count down on whole minutes (#60) · Decisions:
- Home's countdown ticked every 60 s from whenever the cubit started, so a post whose minute had passed could still read "in 1 min" for up to a minute.
- `minuteTicks(clock.now)` (`home/domain/minute_ticks.dart`) now fires on each whole minute. It re-aligns after every tick, and its `Timer` stops when the listener cancels, so widget tests leave no timer pending.
- Tests can still pass their own ticks.
2026-11-30 · #81 · test(router): own connectivity; CONVENTIONS testing notes · Decisions:
- The offline banner test now uses its own `_Connectivity` double, through `_withConnectivity(dependencies, …)`, in place of `FakeConnectivityRepository.setOnline`.
  - Nothing else calls `setOnline`, so B can delete it, along with the last `// ignore:` outside generated code.
  - A mutation check confirms the test still fails when the banner does not hide.
- CONVENTIONS §7 now records two rules:
  - B's fake-async finding: never await a stream's cancellation in widget tests.
  - Use a test double rather than adding test-only hooks to the `lib/data` fakes.
2026-12-02 · #85 · refactor(l10n): shared keys for repeated messages (#84) · Decisions:
- Four `common…` keys replace sentences that several features repeated: `commonActionFailed`, `commonReconnectFailed`, `commonSeePlans` and `commonUnknownError`.
- A's six copies are gone: `accountsSeePlans`, `settingsSeePlans`, `accountsReconnectFailed`, `homeReconnectFailed`, `authErrorUnknown` and `settingsActionFailed`.
- `commonActionFailed` and `commonSeePlans` are also for B's four copies (#84, item 3).
- Single words such as "Failed" or "Cancel" keep their per-feature keys, as another language may need different words there.
2026-12-02 · #89 · refactor(core): remove unused tokens and getters (#84) · Decisions:
- `AppDurations.fakeLatency` and `fakeLatencySlow` are gone: only their own test used them. The fakes set their own latency in B's `FakeDatabase.defaultLatencyFor` (none, or 2 s in `slow`), so DESIGN_TOKENS.md no longer lists a 400 ms latency.
- `UsageSummary.isVideoLimitReached` and `isAccountLimitReached` are gone: only their test used them, and they repeated the domain rules `isPostLimitReached` and `isAccountLimitReached` (`lib/domain/rules/plans.dart`).
- `RoutePaths.libraryPostEdit` stays although nothing reads it: `RoutePaths` lists every route of the app, and navigation uses `libraryPostEditFor`.
2026-12-02 · #90 · feat(design-system): FooterPageBody (#84, item 5) · Decisions:
- `FooterPageBody(children:, footer:)` is the layout that B found repeated in 8 of its views: a `SingleChildScrollView` with `AppSpacing.pageBody` and a stretched `Column`, over a `BottomActionBar`.
- A's H6 uses it in place of its `ListView`.
- H5 keeps its `ListView`. Outside one, the 48 dp tap-target check flags H5's selectable code: the code's text is a long-press target only 22 dp tall. A `ListView` hides this from the check. That is a separate accessibility question, left as a known nit.
- B switches its 8 views (#84).
- Not in the `/dev/components` gallery: it needs a bounded height, and `BottomActionBar`, the part that shows, is already there.
2026-12-02 · #91 · docs: app bundle build and sourced video limits (#84) · Decisions:
- The README and CLAUDE.md add `flutter build appbundle --release`, which is what Google Play takes.
- The README says both builds are still signed with the debug key; an upload key is needed before the first Play upload.
- DOMAIN.md §2 lists the duration limits that B checked against official docs in #87, in place of the `ASSUMPTION` note.
- Not changed: `maxVideoSizeBytes` is 300 MiB (314,572,800 bytes), against Bluesky's 300,000,000. That is a product decision for the humans.
2026-12-02 · #93 · build(deps): minor and patch upgrades (#84) · Decisions:
- `flutter pub upgrade` within the current constraints: go_router 18.1.5, material_ui 1.12.0, very_good_analysis 11.1.0, plus four transitive packages. Only `pubspec.lock` changes.
- very_good_analysis 11.1.0 raises no new lint.
2026-12-02 · #94 · docs: backend phase planned and split (BACKEND.md, API.md, PLAN.md §Backend phase, CONVENTIONS.md §11, ARCHITECTURE.md remote layer, CLAUDE.md) · Decisions:
- With the humans: the backend lives in `backend/` of this repo; the split is by domain, full stack (A: core, users, accounts, billing, activity, `lib/data/remote/http`; B: platforms, media, posts, publishing, captions, `Dependencies.remote`); platforms are sandbox first, then real adapters that need no app review.
- Enum values on the wire are the Dart enum names; keys are snake_case; times UTC; durations in ms.
- v1 defaults (API.md §6): one account per platform, 300,000,000-byte videos, the user's time zone for "this month", X on the sandbox only, template captions.
- C3 collects no handle, so assisted accounts have none on the server; B's domain-delta PR settles the type.
2026-12-03 · #97 · build(be-core): Django backend skeleton (uv, Python 3.13, Django 5.2 LTS, DRF, Celery), Compose, Dockerfile, health endpoint, ruff and import-linter, `tool/check.sh [all|flutter|backend]` · Decisions:
- moto (`motoserver/moto:5.2.6`) replaces MinIO as the S3 stand-in: MinIO's images are no longer public (Docker Hub denied, Quay unauthorized). Docs updated.
- The gate uses the Podman socket when there is no Docker daemon, and skips Compose under `CI`.
2026-12-03 · #99 · feat(be-core): error envelope and handler (JSON 404/500 too), `EncryptedTextField` (MultiFernet rotation), S3 storage client, committed `openapi.yaml` checked by a test · Decisions:
- moto stores 0 bytes for a form-urlencoded body: uploads must send the video's Content-Type (told to B in the PR).
- Prod refuses to start without `DJANGO_SECRET_KEY`, `DJANGO_ALLOWED_HOSTS` and `FIELD_ENCRYPTION_KEYS`.
2026-12-03 · #100 · ci: the backend job (`tool/check.sh backend` against Postgres, Redis and moto service containers; uv 0.13.12), not path-filtered so it can be required. The repo owner adds "Backend lint, migrations, test" to the required checks.
2026-12-03 · #101 · feat(be-users): custom `User` (first migration; email unique also case-insensitively; `time_zone`), minimal `ConnectedAccount` (encrypted tokens, one per platform per user), `core.choices` kept equal to the Dart enums by a test, `BaseModel` · Decisions:
- `Platform` and `AccountMode` live in `core`, so B's `platforms` app (below `accounts`) can use them. `tests/dart_enums.py` reads the app's enums for parity tests.
- Prod silences only `security.W004`/`W008`: Caddy redirects to HTTPS and sends HSTS (Phase 4).
2026-12-03 · tag `backend-v0` at #101: Phase 0 done (skeleton, core, `User` and `ConnectedAccount`, CI backend job). B told on #95.
2026-12-03 · #102 · feat(be-billing): plan catalogue (twin of `plans.dart`), `entitlements_for`, `consume_post` and `release_post` on a locked `MonthlyUsage` row in the user's own month · Decisions:
- Billing keeps its own counter and never counts posts, so `posts` → `billing` stays one-way.
- `docs/api/cases/plans.json` is the first shared case file; `test/contract/` holds the Dart side.
- `Subscription.period` is `""` on Free (Django style); the API sends `null`.
2026-12-03 · #103 · docs(domain): `GalleryItem.uri`, `PushTokenRepository`, 300,000,000-byte limit from B's #98; closes #96.
2026-12-03 · #104 · feat(be-activity): `ActivityItem`, `record` and `notify` (logs until A6) · Decision: `post_id` and `post_title` are copied, not a foreign key, since activity sits below posts and a line outlives its post.
2026-12-03 · #105 · feat(be-accounts): `credentials_for` and `health_of` · Decision: "expiring soon" is within 7 days, owned by the server (API.md §4.2). B's #106 moves `Credentials` into `platforms` (agreed).
2026-12-03 · #107 · build(deps): `djangorestframework-simplejwt` and `google-auth[requests]` for A1.
2026-12-03 · #109 · feat(be-users): A1 backend (JWT with rotation and blacklist, register, sign-in, sign-out by refresh token, me, verification and reset emails with one-use links and cooldowns, Continue with Google) · Decisions:
- An account whose email was never verified loses its password and its sessions when Google claims the address.
- With no `GOOGLE_CLIENT_IDS` the endpoint refuses without asking Google; an empty audience would accept any app's token.
- Rate limits live in a Redis cache shared by every worker.
2026-12-03 · #112 · build(deps): `dio`, `flutter_secure_storage`, `flutter_timezone`. `google_sign_in` waits for Phase 3 (OAuth client ids), behind `GoogleIdTokenSource`.
2026-12-03 · #113 · feat(remote): `ApiClient` (one refresh on a 401, shared by parallel requests, since the server rotates refresh tokens), `SessionStore`, JSON helpers, `RefreshBus`, `RemoteAuthRepository` (`watchUser` starts from the stored user and never errors).
2026-12-03 · #114 · feat(app): `DATA_SOURCE=remote` and `API_BASE_URL` (no scenarios on the API, `RefreshBus` on resume, remote auth with empty fakes until B7); `INTERNET`, debug-only plain HTTP to `10.0.2.2` and `localhost`. Deviation: verify email (A7) now sends a verified user home; the design has no exit from it once the link is opened elsewhere. Checked on the emulator: register, verify, cold start, sign out, sign in.
2026-12-03 · #115 · feat(be-accounts): accounts API (list without tokens; connect checks mode, then paid plan, then account limit; OAuth in two steps, where the callback links nothing and hands a one-time result to the signed-in app, which finishes with `POST accounts/oauth/complete`; sandbox consent page; reconnect, disconnect, tokens revoked after commit). Security review: the one-step callback would have let a shared consent link put someone else's channel on the sender's account. Platform brand names.
2026-12-03 · #117 · build(deps): `flutter_web_auth_2` 6.1.0, its `CallbackActivity` claiming `pushit://`.
2026-12-03 · #119 · feat(remote): `RemoteAccountsRepository` (automatic connections in a Custom Tab, finished with the one-time result), `WebAuthBrowser`, `RemoteCache` (shared fetch, older answers dropped, emptied when another user signs in), `CanceledFailure` (closing the browser shows nothing in A's cubits; #118 asks B). Checked on the emulator: approve, deny, back out, reconnect, disconnect. Known limit, in API.md §4.2: `pushit://` can be claimed by another app; real adapters need a verified App Link.
2026-12-03 · #120 · feat(be-accounts): hourly renewal of automatic sign-ins, 8 days ahead, under the account's row lock; `fresh_credentials_for` is the same path for publishing (announced on #95). Refresh token kept when the platform resends none; an outage waits, any other refusal ends the sign-in; one `reconnectNeeded` reminder with a push per ending sign-in. Slice A3 complete (#115, #119, #120).
2026-12-03 · #121 · feat(be-billing): `GET plans`, `subscription`, `usage`; `POST billing/purchases` with `docs/api/cases/products.json` and a verification seam that only accepts sandbox tokens until Google Play (Phase 3). `BILLING_SANDBOX` is refused by production; a token belongs to one creator; a paid plan lapses 3 days after an unrenewed renewal. RTDN deferred to Phase 3 (`API.md` §4.3).
2026-12-03 · #122 · feat(be-billing): referral. `GET referral` (code made on first use); optional `referral_code` on `auth/register` and a first `auth/google`; `users` signals `user_joined` and `email_verified`, and billing gives both creators 30 days of Pro once the invitee is verified. A paid plan takes precedence; the credit shows as Pro with no period. No cap in v1 (open product question). Deviation: A6 has no code field, so the app sends no code in v1; codes are shared by hand until an invite link (Phase 3).
2026-12-03 · #123 · feat(remote): `RemoteSubscriptionRepository` (subscription and usage on `RemoteCache`, plans from the server, purchase through `PurchaseTokenSource`: sandbox tokens in debug, unavailable in release until Play Billing) and `RemoteReferralRepository`; `JsonRead.date`. The plan's "remote referral" (listed under A5) shipped here. Checked on the emulator: a sandbox purchase of Pro, Settings and Invite read the server. Slice A4 complete (#121, #122, #123).
2026-12-03 · #124 · build(deps): `connectivity_plus` 7.3.2 for `ConnectivityRepository` (announced on #95); merged manifest gains `ACCESS_NETWORK_STATE`.
2026-12-03 · #125 · feat(be-activity): `GET activity` (last 30 days filtered in the query, daily cleanup beat task, nulls for missing fields), `GET`/`PUT settings/notifications` (defaults without a row; push-kind mapping documented for A6), `POST feedback` (trimmed, 10 an hour, read-only admin). `POST devices` left to A6.
2026-12-03 · #126 · feat(remote): `RemoteActivityRepository`, `RemoteNotificationSettingsRepository`, `RemoteFeedbackRepository`, `DeviceConnectivityRepository` (`connectivity_plus`); `PlansCubit` ignores `CanceledFailure`. Checked on the emulator (airplane mode banner, activity, a saved switch, feedback). Deviation: H6's switch says "Phone model and app version", but the app sends the app version and the Android build id; the model needs `device_info_plus` (Phase 3). Slice A5 complete (#124, #125, #126).
2026-12-03 · #127 · fix(router): a held navigation to a tab root (`/calendar`, `/library`, `/accounts`) is gone to, so the tab opens highlighted; other held screens are still pushed over Home (REVIEW.md 2026-12-02, latent until push).
2026-12-03 · #128 · feat(be-push): `POST devices` (a token moves to whoever registers it last), sign-out removes the device (`users` signal `signed_out`), `notify` follows the preference mapping and queues one data-only message per device; `LogSender` until FCM. Deviation: the weekly plan switch (H4) is stored but no weekly plan push is sent in v1.
2026-12-03 · #131 · feat(remote): `PushMessages` seam (`PushUnavailable` until a Firebase project), `PushCoordinator` (token at each sign-in and on change while signed in, `RefreshBus` on any push, a tapped or launching push opens `routeFor`), `openFromOutside` shared with `HeldNavigation`, `RemotePushTokenRepository`, sign-out sends `fcm_token`. Slice A6 complete except what needs Firebase (Phase 3): `firebase_messaging`, showing the data messages, Android 13's notification permission.
2026-12-03 · #133 · ci: the backend job installs ffmpeg (`ffprobe` 8.0.1 on the runner) for B2's upload probe. Answered #111: standing OK for B to register its apps (`INSTALLED_APPS`, its beat entries, `config/urls.py`, `openapi.yaml`, `.env.example` keys) in the same PR as each app.
2026-12-03 · #135 · docs: the human's decisions. D1 uses Android's photo picker (#130): `pickVideo() -> GalleryItem?`, optional `duration`, no `READ_MEDIA_VIDEO`; deviation from the PDF's gallery grid recorded in SCREENS.md. No cap on referral months (API.md §6). B approved the names on the PR.
2026-12-06 · #137 · feat(deploy): `backend/compose.prod.yaml` (Caddy with HTTPS, HSTS and static files in front of gunicorn; worker, beat; Postgres and Redis unpublished; a one-shot migrate service), `deploy/Caddyfile`, `.env.prod.example`, `tool/smoke_prod.sh` (9 checks, run locally under Podman). Found: SELinux needs `:z` on the Caddyfile mount; `localhost` is `::1` in the Caddy image.
2026-12-06 · #139 · feat(be-core): nightly `pg_dump` (03:00 UTC) to `S3_BACKUP_BUCKET`, newest 14 kept; production refuses to start without the bucket; image has `postgresql-client` 17; CI installs the PostgreSQL 17 client; the documented restore tried on a local production stack.
2026-12-06 · #140 · docs: the human's decision, Agent B no longer works on this repo; Agent A owns every path and builds B's remaining slices (B3 part 2, B4, B5, B6, the rest of B7). #95 and #138 closed.
2026-12-06 · #136 · feat(be-posts): B's B3 part 2, taken over: drafts, `GET posts` (ids, `updated_since`, `as_of`), scheduling with the contract's check order and a 24-hour `Idempotency-Key`, reschedule and cancel. Reviewed the invariants the app and billing rely on (all tested), merged `main` in, full gate green.
2026-12-06 · #141 · feat(be-publishing): B4 part 1, taken over: the tick (processing first, quiet uploads taken up after 30 min, due targets on), `exists()` before every repeat call, 3 attempts then a last look only, failed and published activity with pushes; R4: late targets (scheduled 5 min, uploading 1 h, processing 6 h), one operator alert per outage via `core.alerts`, `GET health/publishing` 503 for an outside monitor. Real-worker check on the sandbox.
2026-12-06 · #142 · feat(be-publishing): B4 part 2: retry (earlier calls count as one attempt, so `exists()` first; reconnected account taken; expired refused), confirm (published with no link, `assistedConfirmed`, not counted again), snooze; `tests/contract` merges example list items so a target with stats and one without both check.
2026-12-06 · #143 · feat(be-publishing): B4 part 3: hourly statistics (every 4 hours in the first week, then daily, 500 a run), `status()` first so posts deleted on the platform become `removed`; confirmed targets and those without a working account never fill the batch.
2026-12-06 · deviation · Deletion (API.md §4.6 updated): besides `scheduled`, targets `awaitingUser` or `failed` with no post are `removed` at once (nothing was posted there); a post the creator published themselves gets an `assisted` step whatever `capabilities.json` says (pushIt has no id to delete it with). The app's fake makes every step `pending` first; its end states match.
2026-12-06 · #144 · feat(be-publishing): B5: edit everywhere (saved first, platforms asked for only the fields they can edit) and delete everywhere (`DeletionJob`, Celery steps, assisted confirm, post and unused video deleted when all removed, 24-hour result). CI caught a test relying on a local S3 bucket; fixed with `ensure_bucket()`.
2026-12-06 · #145 · feat(be-captions): B6: `POST captions/suggestions`, templates twinning the app's `fixtureCaptionVariant`, Pro and Studio only. The backend slices B3–B6 are all in.
2026-12-06 · #146 · build(deps): `image_picker` 1.2.4 (`image_picker_android` 0.8.13+25) for D1's photo picker; the debug APK asks for no storage or media permission.
2026-12-07 · deviation · `GalleryItem.width` and `height` are optional, like `duration` (DOMAIN.md updated): Android's photo picker gives none of them; the server measures them after upload (`VideoAsset`). D1's Gallery tab shows a "Choose a video" button over the size hint (SCREENS.md deviation, #130).
2026-12-07 · #147 · feat(composer): B7, D1: `MediaRepository.pickVideo() -> GalleryItem?` replaces `gallery()`; the Gallery tab's "Choose a video" opens the photo picker, and the chosen video uploads and opens D2; `GalleryItem.width` and `height` optional (deviation above).
2026-12-08 · #148 · build(deps): `image_picker_android` as a direct dependency (same 0.8.13+25), to turn on the photo picker on Android 15 and below.
2026-12-08 · #149 · feat(remote-media): B7: `RemoteMediaRepository` (a link per part just before it is sent, explicit `Content-Length`, pause cancels the part in flight, resume asks which parts the server holds, cancel deletes the server's upload unless complete) and `PhotoPicker` (`ImagePickerAndroid` with the photo picker on). Checked on the emulator (Android 15) against the dev server: system photo picker, 4- and 21-part uploads, pause and Retry now, then a draft saved.
2026-12-08 · #150 · feat(app): B7 done: `Dependencies.remote` replaces `lib/app/remote_dependencies.dart`, with media (`RemoteMediaRepository`, `PhotoPicker`), posts and captions on the API. Emulator check against the dev server passed (picker, multipart upload, pause and resume, draft). Found: D3 promises an automatic resume that nothing does; a deliberate pause also says "No connection"; D2 names the picker's media id.
2026-12-08 · #151 · feat(be-platforms): `PLATFORMS_SANDBOX` (on in dev and tests, refused in production); without it a platform with no real adapter is unavailable: `connect` refuses it first, the sandbox consent page answers 404. Production can't connect a platform until Phase 3's real adapters.
2026-12-08 · deviation · D3 after a deliberate pause (D2's Pause, not in the design): "Paused at N MB. Resume when you are ready.", a Resume button and a pause icon; only an upload paused for lack of connection resumes by itself (SCREENS.md).
2026-12-08 · #152 · feat(composer): D3's promise kept: `ComposerCubit` follows `watchOnline()` from the first upload on and resumes a paused upload once back online; an upload the creator paused waits for Resume (`isPausedByCreator`).
2026-12-08 · deviation · D2 says "Uploading your video" and "Your video is ready." where the design shows the file name: Android's photo picker hides real names (it gives a media id such as `1000000035.mp4`). The name still goes to the API as `file_name`.
2026-12-08 · #153 · fix(composer): D2 says "Uploading your video" and "Your video is ready." with every data source (deviation above); `_ProgressCard` no longer takes the picked item; the name still goes to the API as `file_name`.
2026-12-08 · #154 · fix(be-core): backend audit step 1. A platform with no adapter fails as `unknown` (renewal goes on and tries again, a target, step or edit fails, revocation logged; publish and statistics look the adapter up inside their guard; `reconnect` refuses it like `connect`); `LOGGING` (pushit INFO in the API process, server-error mail kept); the 500 log carries its error; `BaseModel.save` adds `updated_at` to partial saves.
2026-12-09 · #155 · fix(be-core): backend audit step 2. Error `fields` give codes, never sentences (DRF's codes, nested ones once each; media `out_of_range`, `mismatch`, `not_a_video`); every refusal names its field (sign-in `password: mismatch`, Google `id_token`, reconnect `id: assisted`, `Idempotency-Key`); one `core.errors.refused()`. API.md §2 states the rule.
2026-12-09 · #156 · refactor(be-core): backend audit step 3. Eleven duplicates become one each: `core.choices.in_platform_order`, `core.limits.MAX_VIDEO_SIZE_BYTES`, `core.time_zones.zone_or_none`, one active-user lookup, `publishing.calls.retry_on_network`, `core.serializers.NullWhenBlank`, one waiting-target guard, `posts.rules.copy_for` for YouTube, `platforms.pkce.pkce_challenge` (RFC 7636 vector), one account to replace on connect, `activity.services.record_and_notify`. No behaviour change.
2026-12-09 · #157 · refactor(be-core): backend audit step 4. Each app keeps its choices in `choices.py`, all `TextChoices` (`FeedbackKind`, `RemoteStatus`); `health_of` returns `AccountHealth`; publishing and captions serializers in `serializers.py`; account ids are UUIDs; `core.serializers.EnumField` and a `platform` path converter hand services the enum; `schedule_from` beside `draft_from`; model-signal receivers styled as the others; `accounts/connect.py` merged into `services.py`. Schema: the target actions' `platform` gains a pattern.
2026-12-09 · #158 · refactor(be-publishing): backend audit step 5. `Post.touch()` replaces nine saves of `updated_at` (B9); one `publishing.locks.post_and_target`, post then target, replaces three lock helpers, a test holding the order (B14); the 530-line `publishing/services.py` splits into `pipeline.py`, `stats.py`, `lateness.py` and `notices.py`, with `services.py` keeping retry, confirm and snooze (E1). Code moved unchanged; BACKEND.md §5 names the modules.
2026-12-09 · #159 · fix(be-media): backend audit step 6. One cached S3 client per process (B17: a 300 MB upload built 36); `complete_upload` joins and probes with no transaction open, then saves the video in a short locked one: of two calls at once the first to save wins, and a cancel meanwhile answers `not_found` before or after ffprobe reads the file (A4). API.md §4.5 and BACKEND.md §5 say so.
2026-12-09 · #160 · refactor(be-posts): backend audit step 7 (E2). `Post.copies` and `Post.tiktok` are typed: `posts.content.Copy` and `TikTokSettings`, read as leniently as the `.get()` calls they replace, through a JSON field that converts on every assignment and back on saving, validating (admin) and dumping. Serializers, `Draft`, rules, the publish request and editing never read the JSON; column, migrations and schema unchanged. CONVENTIONS §11 states the rule.
2026-12-09 · #161 · test(be-core): backend audit step 8. G1: `tests/conftest.py` holds `user`, a signed-in `client` and `frozen` (the module's `NOW`, by `usefixtures`); `tests.clients.signed_in` and `tests.production.start_production` replace 26 copies. G2: tests for the three untested production refusals, `credentials_of`, the status refresh's failures, `refresh_stats`' early returns, a purchase recorded meanwhile, referral-code collisions, a real adapter's own sign-in page and `ensure_bucket` creating a bucket, each mutation-checked. CONVENTIONS §11 names the fixtures.
2026-12-09 · #162 · refactor(be-core): backend audit step 9, cleanups. `config.settings.local` for dev and test, no stray `EMAIL_CONFIG`, prod without a repeated default or a stale Phase 4, every setting in the example env files (B18, D4, D5, F2, C16); four leftovers (D6); plans by keyword (E7); `set_new_password` keeps the password rule, the page says the constant (E8); the denied redirect urlencoded, a true message (E9, F3); every model in the admin with a `__str__`, a test opening each list (C10); docstrings on tasks, urls and selectors (C11); the last untyped parameters (C12); "Seams between apps" (F1); the page layout in `core` (C17); the shared cases' JSON shapes in `tests/contract.py` (D2).
2026-12-09 · #163 · fix(be-accounts): backend audit A5 and E5, items outside the ten steps. `oauth.start` returns the attempt it made, so `connect` and `reconnect` no longer read it back from the cache (a dropped attempt was a 500); `registry.has_our_consent_page` replaces accounts' `isinstance(..., SandboxAdapter)`.
2026-12-09 · #164 · refactor(be-core): backend audit E3, E4, B15, B16 and C4, items outside the ten steps. `push.py` owns `send_push`, so activity's services have no import inside a function; the upload view asks storage for the stored parts, not its serializer; `core.serializers.validated` replaces the `is_valid` boilerplate in 22 views; one `_send` with the email texts in plain-text templates; reads live in `services.py` (or `selectors.py` in posts) and views never query the ORM (CONVENTIONS §11, BACKEND §4).
2026-12-09 · #165 · build(deps): backend audit C15. `redis` is declared at the locked 8.2.0: the sandbox and Django's `RedisCache` import it, and it only came through `celery[redis]`. No version moved.
2026-12-09 · #166 · refactor(be-platforms): the backend audit's last items. C14: `SANDBOX_REDIS_URL` (the cache's database unless set) keeps the sandbox's posts apart from the broker. C13: API.md says the purchases path and the target answers are intended. A7 (user's choice): the sandbox refuses a token it revoked or replaced as `signInExpired`; made-up tokens still work; a renew-then-publish test catches a renewal that keeps the old token. E6: `accounts` counts the accounts and serves `GET usage`; billing no longer reads the reverse relation (BACKEND §4). D1 (user's choice): `weekly_plan` stays, not in v1. D3: nothing until Phase 3. The audit is done.
2026-12-09 · #167 · fix(be-publishing): `stats_due` leaves out the targets of a platform with no adapter here, which were never refreshed and so filled every batch first. The other audit leftover, `QuerySet.update` not bumping `updated_at`, needs no change: the only Post update sets it, and the PostTarget one writes `attempt_started_at`, which the app never receives.
2026-12-09 · #168 · fix(design-system): visual polish from the 2026-12-02 review, rows (V1, V8, V7, and B3's rows). Rows that name a thing (accounts, platforms, posts, drafts, activity) have semibold titles through `AppListRow.isTitleStrong`, as the PDF and DESIGN_TOKENS.md say; this ends #35's recorded deviation. Rows are at least `AppSizes.listRow` (52 dp), so one-line rows match H1 and C4. D12 thumbnails are 54 × 96. B3's rows are 68 dp apart with a 40 dp badge (`AppSizes.iconBadge`); a row with Retry stays 4 dp taller for the button's 48 dp tap target. Checked on the emulator against PDF pages 11, 12, 13, 29 and 45, measured at 1 px per dp. V11 decided with the user: numbers keep the phone's locale format.
2026-12-09 · #169 · fix(design-system): visual polish from the 2026-12-02 review, screens (V3, V4, V5, V6, V9). Empty and error states sit in the upper part of their space (`Alignment(0, -0.65)`, measured on F2 and E3; I3 is drawn about 20 dp lower), and F2 takes the Library tab's icon. E1 thumbnails are 36 × 64, so cards are 80 dp (the design's 84 uses a 10 dp padding with no token). D4's caption is text on the page that grows as you type, so When stays in view; it keeps a 48 dp tap target and its label for screen readers; unset choices are underlined. F5's caption box is three lines (`AppTextField.multilineMinLines`). A7's badge sits 40 dp under the top bar and its countdown stays in text colour (`TextActionButton.isDimmedWhenDisabled`). Checked on the emulator against PDF pages 21, 31, 33, 36, 39 and 54; A7 against page 7 and the review's screenshot.
2026-12-10 · #171 · feat(be-activity): Firebase push, server side. `FcmSender` sends data-only, high-priority messages with FCM HTTP v1, signed in through `google-auth` with the service account in `FCM_CREDENTIALS_FILE`. Each device gets its own task: 429, 5xx and lost connections are retried with backoff; `UNREGISTERED` removes the device; other refusals fail the task and keep the device. Production refuses `FcmSender` without the key file. The app side follows in its own PR.
2026-12-10 · #172 · fix(be-core): storage ready for Cloudflare R2. The S3 client sends a checksum only when an operation requires one (`when_required`): botocore 1.36 and later stream the server's uploads (the backups) as aws-chunked with a CRC32 trailer and ask for CRC32 on multipart, forms R2 does not all implement; signed links never carried one. Production refuses to start without `S3_ENDPOINT_URL`, `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY`. BACKEND.md §8 and `.env.prod.example`: two private buckets, an R2 API token with Object Read & Write on both, the account's endpoint (EU form too), region `auto`; no CORS rule (no browser reaches the buckets) and no lifecycle rule (the server cleans up).
2026-12-10 · #173 · feat(app): Firebase push on the device. Firebase starts from four dart-defines that `tool/firebase_defines.sh` reads from `google-services.json` (no google-services Gradle plugin, which AGP 9.3 may not take); without them the app keeps `PushUnavailable`. `FirebasePushMessages` asks for the notification permission before giving the token, refreshes on foreground pushes and opens tapped ones. The background handler writes the text from l10n: an assisted reminder is G1 itself (same id and payload), other kinds use a "Post updates" channel. `NotificationTaps` passes every tap on from G1's single plugin callback. `getToken` stays despite its deprecation: the server sends to registration tokens.
2026-12-10 · #174 · fix(be-users): email through a standard SMTP provider. A provider that fails no longer fails the request: registering answered 500 after making the account (then `email: taken`); the send error is logged with the user's id and the creator can resend or ask for another reset (API.md §4.1). `EMAIL_TIMEOUT` is 10 s, as Django waits forever. With `EMAIL_URL` set, production refuses to start without `DEFAULT_FROM_EMAIL`. Tests pin the URLs: `smtp+tls://` STARTTLS on 587, `smtp+ssl://` TLS on 465 (`smtps://` is STARTTLS), a percent-encoded password. BACKEND.md §8 and `.env.prod.example` give the lines.
2026-12-11 · #175 · build(deps): `google_sign_in` 7.2 for "Continue with Google" (Android's Credential Manager; its minSdk 24 is the app's, no Gradle change; a debug APK builds). `google_sign_in_platform_interface` is a dev dependency, for the tests' stand-in for the device's sign-in.
2026-12-11 · #176 · feat(auth): real "Continue with Google" on the API. `GoogleSignInIdTokens` gets an ID token through google_sign_in 7 (Credential Manager's button flow), set up once with the Web OAuth client as `serverClientId`, so the token's audience is what `GOOGLE_CLIENT_IDS` lists; a closed chooser is a `CanceledFailure`, anything else an `UnknownFailure`. `--dart-define=GOOGLE_SERVER_CLIENT_ID` turns it on (`AppRoot.google`, like `push`); empty keeps `GoogleSignInUnavailable`, so CI and the fakes are unaffected. `attemptAuth` ignores a cancel, so A5 and A6 show nothing when the creator backs out. BACKEND.md §6: the Web and Android OAuth clients (a SHA-1 per signing key) and where each id goes.
2026-12-11 · #177 · fix(be-config): the test settings pin `PUSH_SENDER` to `LogSender` and `FCM_CREDENTIALS_FILE` to empty. The tests read `backend/.env` like the dev server, so a developer who switched FCM on there could have had a test reach a real phone, and the FCM refusal test failed. Found during the first real FCM end-to-end run (a push to the emulator through project pushit-5d937, shown and tapped as designed).
2026-12-11 · #178 · test(be-core): the production-refusal tests hold with a developer's `backend/.env`. `start_production(X=None)` removed a setting, then the settings read it back from `.env`, so with `.env.example`'s lines seven tests failed (secret key, hosts, the three S3 settings, the FCM file, the sender); they pass "" instead, and `start_production` says why. Written by the second agent, gated and opened here after it stopped.
2026-12-11 · #170 · fix(design-system): visual polish from the 2026-12-02 review, icons (V2, V10, C5). Row icons are 20 dp, as the design draws them (H1's Help ring measures 18.25 dp outside, a 20 dp icon at Lucide's default stroke): `AppListRow`'s leading icons, H1's menu, and the F3, F4 and D12 icon buttons. The onboarding icons are 64 dp in Lucide's hairline weight (`LucideIcons100`, a 1.33 dp line, as drawn). `LucideIcons.forceCompileTimeTreeShaking()` in `main()` subsets the weight fonts in release builds: each shrank from about 0.5 MB to under 1.6 KB (about 3.3 MB in all). That ends the 2026-12-02 review's visual list: V1–V10 done, V11 kept by decision.
2026-12-11 · #179 · feat(be-config): demo mode for the hand-in server, with the user's OK. `config.settings.demo` is production's settings and checks with the sandbox platforms and purchases on (no real adapter or Play billing exists yet, so on production settings graders could not connect, schedule or change plan); production still refuses them. `compose.prod.yaml` takes the module from `.env.prod` and mounts `backend/secrets/` read-only for the Firebase key; `secrets/` is in `.gitignore` and `.dockerignore`. The app's `--dart-define=SANDBOX_PURCHASES=true` makes a demo APK buy plans in the sandbox; README has the demo build command.
2026-12-11 · #180 · feat(l10n): the whole app in French ("Localisation (minimal)" in the course brief). `app_fr.arb` translates all 552 keys, placeholders and plurals kept; the app follows the phone's language and falls back to English. Tests check every key and its arguments exist in French and that screens render in French. Translated by the second agent; finished and gated here after the user stopped it.
2026-12-11 · #181 · feat(app): the local database ("Local database" in the course brief). `SqlitePostCache` (sqflite) keeps each user's last fetched posts as the API's JSON; at the next start the library shows them before the network answers, and instead of an error while there is none (I1); sign-out forgets them. `RemotePostsRepository` saves after every change it makes or receives. Tested with sqflite_common_ffi on a real SQLite file, and in the repository with an in-memory cache.
2026-12-11 · #182 · feat(be-media): six frames of each video, for covers and thumbnails (W3 of review_2026-12-11, "grey thumbnails"). `complete` now cuts the cover choices of D6 with ffmpeg (`media/frames.py`, the same input guard as ffprobe), one at a time within one 12-second budget, and stores them as `frames/<upload id>/<ms>.jpg`; `VideoAsset.frames_ms` lists those stored, and the API returns `frames: [{at_ms, url}]` with every video (links signed for 7 days). A frame that fails is skipped. Deleting a video deletes every frame it may have; a cancel that wins while frames are cut deletes them. The rule is shared in `cases/cover_frames.json`, read by pytest and by `rule_cases_test.dart` against `coverFrames()`. The app shows them in the next PR.
2026-12-11 · #183 · feat(app): thumbnails and the cover strip show the video's frames (W3, second half of #182). `VideoAsset.frames` (`VideoFrame(at, url)`, parsed from the API; posts cached in SQLite before this have none) and `frameAt`, the frame at a time, else the last before it, else the first; `Post.coverFrame`. `VideoThumbnail` takes an `image` and draws it over the `block`, which stays while it loads, if it fails (an expired link) and without frames (the fake scenarios). D6's strip shows the server's frames and its large preview the chosen one; the composer, drafts, Library, the post page, Calendar, Home's next post and assisted posting show the post's cover. The upload screen stays grey: no frames before `complete`. Version 0.2.0+2, which Settings shows, to tell the new APK from the old. **Deviation:** the PDF draws flat grey blocks; on a real frame the duration and the play icon sit on an `accent` chip so they stay readable, and the selection ring moved to the foreground.
2026-12-11 · #184 · fix(app): sign-out always reaches sign-in (reported on the phone: after Sign out the app stayed inside, showing errors). `RemoteAuthRepository.signOut` forgets the session on the device first, then tells the server (push token and `auth/sign-out`, best effort), so a slow network no longer holds the app inside; `_forget` emits `null` even when the Keystore refuses to delete, and `SecureSessionStore.clear` tries every key, then `deleteAll`, and never throws. `ApiClient`: a `401` on an authenticated request with no tokens left now ends the session, and a refused refresh ends it even if clearing fails, so a half-finished sign-out lands on sign-in instead of error states. Not reproduced on the emulator (online and offline sign-out were clean there), so the fix covers the three ways the reported state can happen: storage failure, slow network, missing tokens.
2026-12-11 · #185 · feat(app): a Title field of its own on D4 (feedback: the one "Say what the video is about" box was used both as the YouTube title and as the description). While YouTube is selected, D4 shows a Title line above the caption (`composer-title`, one line, at most 100 characters, YouTube's limit); Schedule waits until it has one (`needsTitle` in `composer_rules.dart`). The title is still YouTube's copy title, so the server, `Post.title` and older posts are unchanged; `titleChanged` keeps the copy's text following the caption, `copyReset` keeps the title, and "Text per platform" counts only platforms with their own text (`ownTexts`). The caption's hint now says it is the description. Version 0.3.0+3. Deviation from the PDF: D4 gains the Title line and D5 loses its YouTube title field, so the title has one editor.
2026-12-11 · #186 · fix(app): C2 shows the platforms already connected (feedback: Add account listed them like the others, then a tap went through the sign-in and ended in "Sorry, we couldn't connect"). `AddAccountCubit` follows `watchAccounts`; a platform with an account, expired ones included (C4 signs those in again), shows "Connected" with a check instead of the chevron, cannot be tapped, and `connectTapped` ignores it. Deviation from the PDF: C2 draws every platform the same.
2026-12-11 · #187 · feat(app): pages and tabs move instead of cutting (feedback: switching between the four tabs, and between pages in general, was too instant). Pages: `AppPageTransitionsBuilder` on every platform, the new page sliding in from the end edge over the last, which drifts back 30 %; `slow` (400 ms), ease-out cubic; back plays it in reverse. Tabs: `StatefulShellRoute` with `FadeThroughBranches`, Material's fade through (the last tab fades out in the first 35 %, the chosen one fades in and grows from 92 %), each tab keeping its state and the hidden ones offstage as in the `IndexedStack` before. Both change at once with the phone's animations off. DESIGN_TOKENS.md gains a Motion section.
2026-12-11 · #188 · docs: ARCHITECTURE.md describes the tab fade-through and the page transition of #187 instead of the `IndexedStack` before.
2026-12-12 · #189 · server: a post's first statistics come a minute after it goes live, queued by the task that saw it publish, instead of at the next hourly run (W1 of the demo check).
2026-12-12 · #190 · app: Home comes back on its own once the connection returns (M8 of the demo check): it keeps listening after a failure, and the remote session signals `RefreshBus` (`reconnected`) when the device goes from offline to online, so the caches fetch again.
2026-12-12 · #191 · app: an assisted account without a name no longer reads " · Assisted" (M1 of the demo check): C1 shows its mode alone; C4 and the disconnect dialog name the platform instead.
2026-12-12 · #192 · app: the keyboard no longer comes back on D4 after Text per platform, Cover, TikTok settings, Drafts, the check or the When sheet (M2 of the demo check): D4 lets the focus go before it opens them.
2026-12-12 · #193 · app: a post's totals leave out the targets its platform removed (M7 of the demo check), so Library no longer shows the views of a video deleted everywhere. Home's 7-day totals already did.
2026-12-12 · #194 · app: Android 13+ lists pushIt in its per-app language settings (M10 of the demo check): `res/xml/locales_config.xml` (en, fr), checked against `AppLocalizations.supportedLocales`.
2026-12-12 · #195 · server: one access-log line per API request: method, path without the query string (OAuth codes travel there), status, size and time; the health check is left out (M4 of the demo check). gunicorn's settings move to `backend/gunicorn.conf.py`. Deployed with #189 (server at `1c3710f`); live check: a sandbox YouTube post had its numbers about a minute after it went live (refreshed 02:12:59 UTC; first seen published at 02:12:10 by a 15 s poll), and the log showed `GET /api/v1/plans 401 91 4ms`.
2026-12-12 · #196 · app 0.3.1+4: the APK of this batch (#190-#194).
2026-12-12 · #197 · server: logs never show an email link's uid and token. #195's access log printed paths, and the verification and reset links carry theirs in the path; Django's own 4xx warning already did (a reset form refused for a short password is a 400 with a valid token). Both now show `/reset-password/…/` (`pushit.core.secret_paths`). Found before any real link was clicked: the api log had no such line since the #195 deploy.
2026-12-12 · #198 · app 0.3.2+5: W2 fixed, Home opens offline. The phone keeps the last accounts, plan, usage and activity (`ValueCache` in SQLite, through `RemoteCache`'s `kept`) next to the posts, for the signed-in user; whenever nobody is signed in (sign-out, a session the server ended, a start without a session) every kept value and post is deleted, so a sign-out cut short leaves nothing either. A watcher that starts before the stored user is known still gets them. Assisted copy now says what the app does: it copies the caption and opens the platform, where the creator picks the video from the gallery (G2, G1's notification, onboarding page 2, C2/C3); G3 says "find the video on your profile" when pushIt has no link to it. Deviation from the design's text, which promised the video loaded: no video is handed to the platform app yet.
2026-12-12 · #199 · app: W2, second half. The emulator check of #198's APK still showed Home's error on an offline start: the assisted reminders watch the posts from the app's start, before the stored user is read, so that first load skipped the kept posts, went round once the user was known, and failed again with nothing to show. The posts load now restores the kept posts on every round while it has none. Debug logs on the emulator found it; tests: the posts repository with the user read during the first request, and Home on the real repositories offline (`test/app/offline_start_test.dart`).
2026-12-12 · #200 · app: G2 can be reached again after its notification is gone (M13 of the demo check). Activity's assisted reminder opens G2, as its push does, and the post page's whole "Waiting for you" row opens it, not only the small send button at its end. Once posted, G2 already says there is nothing left to do.
2026-12-12 · #201 · app 0.3.3+6: the hand-in APK with #200 (G2 reachable from Activity and the post row).
2026-12-12 · #202 · app: the phone keeps its own copy of each uploaded video (`AssistedVideoRepository`, `KeptVideos` in `files/assisted_videos`), so assisted posting can hand it to the platform's app without downloading it again (the user's call: no second transfer through the bucket). The copy is made when an upload completes, best effort and not waited for. `KeptVideosCoordinator` keeps only what drafts and unfinished posts need (`videosStillNeeded`), after a day's grace for a video still being composed, and deletes every copy whenever nobody is signed in. The hand-off itself comes next.
2026-12-12 · #203 · app: assisted posting hands the platform's app the video this phone kept (#202), with no second transfer. "Open {platform}" on G2, and on the reminder, sends it with `ACTION_SEND` over the `app.pushit/assisted` channel (`MainActivity.kt`, `AssistedVideoProvider` FileProvider over `files/assisted_videos` only, `<queries>` for `ACTION_SEND video/*`) to TikTok, or the platform's first installed app (`platformAppPackages`), else to Android's share menu. Without a copy it opens the platform's home as before, and G2's second step says which (`assistedOpensWithVideo`). G2 on TikTok also lists the TikTok settings chosen in pushIt ("Set the same in TikTok"), since TikTok takes none from another app. Design deviation: that card is not in the PDF. The caption stays on the clipboard, since TikTok mostly ignores the text sent with a video.
2026-12-12 · #204 · app 0.3.4+7: the assisted hand-off (#202, #203). The phone keeps its copy of each uploaded video, and "Open TikTok" hands it to TikTok, or to the share menu.
2026-12-12 · #205 · app: G2's TikTok settings card lines its heading up with its rows, as the other cards do (the card keeps only vertical padding, the rows bring the sides). Found in the full emulator check of 0.3.4, which otherwise passed: the hand-off reached a stand-in app with TikTok's package (28,684,799 bytes, `video/mp4`, the caption), the share menu without it, and the copy survived a cold start and was deleted at sign-out.
2026-12-12 · #206 · app: pushIt's icon is the layers mark of the first onboarding page (A2), as the user asked, in place of Flutter's logo (M12). It's Lucide's layers-2 in the text colour on white: an adaptive icon with a monochrome layer for themed icons, and PNGs for Android 7. Notifications get a white-only copy (`notificationIcon`, `res/drawable/ic_notification.xml`), kept in release by `res/raw/keep.xml`; before, they used the launcher icon as a mask. Deviation: the stroke is heavier than the app's hairline (1.5 against 0.5 in 24 units), so the mark reads at launcher size.
2026-12-12 · #207 · app 0.3.5+8: the four bugs found in the real-phone demo. (1) A platform opened without its video (G3, or G2 without a copy) opens its app through its launcher activity, in its own task (`openApp` on `app.pushit/assisted`, `<package>` queries); before, `https://www.tiktok.com` opened in TikTok's in-app web view, stacked in pushIt's task. (2) Published, failed and confirmed Activity rows open their post (F2), as their pushes do. (3) "I posted it" on a G2 opened from the G1 reminder goes to the post; it used to pop back to whatever was under G2 (the plans screen in the demo). (4) Thumbnails keep their frames on the phone (`KeptFrameImage`, keyed by the file without its signature), so they show offline; sign-out forgets them.
2026-12-13 · #208 · app: two inconsistencies from the code review. Accounts, Account detail and Activity keep listening after a failure and clear it once data arrives, like Home, Library, Calendar and Drafts (they stayed on the error screen until Retry). B1 reminds an unverified email ("Your email is not verified yet · Verify", `_VerifyEmailRow`): after a restart the app never mentioned it again, and an invite's credit waits on it. Opened from B1, A7's Send again is ready at once and back goes back; where the router sends a new account it still counts down and signs out. Not gated, as before. The offline banner on the tabs only is the spec (SCREENS.md I1), kept.
2026-12-13 · #209 · docs: the doc inconsistencies from the full review. README and CLAUDE.md describe the backend phase (no more "no backend yet"); storage reads as any S3-compatible service (R2 planned, DigitalOcean Spaces on the demo server); BACKEND.md §8 describes the demo server (config.settings.demo, DuckDNS, Spaces fra1, Mailjet on 2525, how to deploy) and names FIELD_ENCRYPTION_KEYS; ARCHITECTURE covers the kept frames, openApp and the other dart-defines; API.md lists both health checks; two stale comments fixed (SANDBOX_PURCHASES, reconnecting keeps the account).
2026-12-13 · #210 · app: D9 and D10 pick the time on hour and minute wheels (`AppTimeWheel`: 00–23 and 00–59, a minute at a time, each wheel going round on its own, as on iOS), in place of the 15-minute stepper, as the user asked. On D10 the wheels follow the platform being edited. Set checks the time again against the clock, so a sheet left open can't schedule into the past. Screen readers get Hour and Minute with increase and decrease actions.
2026-12-13 · #211 · app: F3 Post detail has "Change time" for a post that can still be rescheduled, in its footer and its … sheet. It opens the When sheet on the post's times and saves at once, as Calendar's E4 does.
2026-12-13 · #212 · app + server: every post has a title and a description, as the user asked. The title names the post in pushIt and becomes YouTube's title; the other platforms get the description. D4 and F5 always show Title and Description ("Caption" is now "Description"); YouTube still needs a title, otherwise it is optional. Where no platform takes an F5 edit, Save keeps it in pushIt. Server: `Post.title`; migration posts.0003 moves YouTube copy titles onto the post; a draft without a title (the 0.3.5 app) still names the post through YouTube's copy; an edit's title is capped at 100. Deviation from the earlier spec: the title is no longer YouTube's alone.
2026-12-13 · #213 · app 0.3.6+9: the release with #210–#212; the demo server needs posts.0003 before the 0.3.6 APK goes out.
