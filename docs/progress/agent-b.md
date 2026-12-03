# Progress — Agent B

One line per merged PR: `YYYY-MM-DD · #PR · what was merged · decisions or deviations`.

2026-11-28 · #4 · Domain layer: enums, entities, repository interfaces, business rules (post status, platform capabilities, video limits, plans, schedule validation, TikTok readiness, D8 platform check) · Decisions:
- Added `TargetFailureReason` (enum) for `PostTarget.failureReason`, so entities hold no display text.
- `Post.title` is derived: the YouTube title when set, else the first caption line. No stored title field.
- `PostTarget.accountId` and `scheduledAt` are nullable, for drafts only (no account or schedule yet).
- Entities keep `const` constructors and expose collections through unmodifiable views; callers must not mutate what they pass in.
- `confirmAssisted` also confirms an assisted deletion (G3) while a post is being deleted.
- An expired account counts as `NotConnected` in the platform check; `expiringSoon` still counts as connected.
- Durations other than Facebook's 90 s are marked `ASSUMPTION` in `rules/video_limits.dart`. Resolved: checked against official sources in #87.

2026-11-28 · #7 · Fake data: `Dependencies` + `Dependencies.fake`, one shared `FakeDatabase`, fixtures, the six scenarios, upload and deletion simulations · Decisions:
- Fixtures follow B1, E1, E2 and the docs. Where mock-ups disagree, the data wins:
  - "Studio tour, part 2" is today 19:00 (B1, E1, docs), not Tue 17 Nov (F1, D4, D9, D13).
  - "Behind the desk" is assisted on Instagram today 21:00 (E1, G1, G2), not published yesterday (F1, B3).
  - "Mic test": YouTube published, Instagram processing, TikTok failed (F4); 0:21 video (F4 reuses 0:38).
  - Extra published posts "Desk cable fix" (Mon 12:00) and "Lighting test" (Wed 18:30) from E2.
  - Stats add up to B1's last 7 days: 12 480 views, 1 932 likes, 214 comments. Morning b-roll matches F3.
  - Drafts are not on the calendar (E2 shows them on Fri and Sat; D12 says Unboxing has no time set).
  - Morning b-roll deletes: YouTube automatic, Instagram and TikTok assisted (docs), not Instagram automatic and Facebook (F6, F7).
- `freeLimit` keeps the populated posts and activity; only the plan, accounts (no TikTok) and usage differ.
- Auth starts signed out in every scenario; `signInWithGoogle()` signs in as "Lyes B.".
- `error` fails list loads only (posts, post, accounts, activity, gallery, caption suggestions), so sign-in and settings still work.
- `offline`: uploads pause and automatic deletes fail; reading the cached data still works.
- Cancelling a scheduled post removes it and gives back one video of the month's usage.
- Dev-menu hooks live on the fakes: `FakePostsRepository.triggerAssistedReminder`, `FakeConnectivityRepository.setOnline`.


2026-11-28 · #12 · F1 Library (tabs, status lines, platform marks) and F2 empty, with the shared skeleton and error views · Decisions:
- Domain rule `relativeDayOf` added for "today / yesterday / tomorrow" labels.
- Tabs: Scheduled = scheduled or publishing; Failed = failed or partially failed; drafts never show.
- View counts use the locale's grouping ("8,204"); the mock-up shows "8 204".
- `/library` still routes to `PlaceholderPage` until `app_router_test` provides repositories (issue #9). Resolved: `/library` shows F1, and A removed `PlaceholderPage` (#70).
- Reported to A on #9: `AppSegmentedControl` truncates "Scheduled" and "Published" at 412 dp.

2026-11-28 · #14 · F3 post detail (totals, per-platform status, links, refresh age) and F4 failure card with reconnect and retry · Decisions:
- Statistics (totals, per-platform views and likes, refresh age) show only on plans with statistics; otherwise rows show the publish time.
- F4 header reads "Failed Thu 12 Nov, 13:30" (F3's absolute style) instead of "Today, 13:30".
- "Reconnect and retry" reconnects directly until A exports `showReconnectDialog` (C5, issue #9). Resolved: F4 asks through C5's `showReconnectDialog`.
- The "···" button opens a sheet with Edit everywhere and Delete everywhere.

2026-11-28 · #17 · F5 edit everywhere (title, caption, per-platform scope, apply count) · Decisions:
- Rows follow the post's real targets; F5's Facebook row for "Morning b-roll" is not shown (the fixture has no Facebook target).
- Platforms not posted yet take the whole edit before they go out; published ones follow the capability table.
- The form loads the post once; cubits avoid `Stream.first` on the fakes, which hangs widget tests (the cancel completes outside the test's fake clock).

2026-11-28 · #20 · F6 delete confirmation, F7 live delete result, and the library routes serving the real F1–F7 pages · Decisions:
- Rows follow the post's targets and the capability table: Instagram and TikTok deletes are assisted (F6 shows Instagram automatic and a Facebook row).
- F7 Retry runs `deleteEverywhere` again: failed automatic platforms retry, assisted ones keep waiting.
- "Open <platform>" pushes G3 (`assistedDeleteFor`); Done and close go to `/library`.

2026-11-28 · #21 · F4 opens A's reconnect prompt (C5) before reconnecting and retrying · Decisions:
- The account is the failed target's, else any account on that platform; without one it reconnects and retries directly.

2026-11-28 · #23 · Composer part 1: D1 pick video (gallery and drafts tabs), D2/D3 upload, D12 drafts; a shell route shares one ComposerCubit across /compose · Decisions:
- D1 preselects the first gallery video, as on the mock-up.
- Continue (D2 → D4) stays available while uploading; it is disabled only after a failed upload.
- D12 rows read "Edited <age> · <time or no time set>"; the mock-up's "3 platforms" variant is not used.
- New domain rules: `draftFromPost` and `elapsedBetween` (moved from the library).

2026-11-28 · #25 · Composer part 2: D4 composer, D6 cover, D7 TikTok settings; closing saves a draft · Decisions:
- Default platforms: every connected platform the video fits (X only with a plan that has X), applied once; a resumed draft keeps its own.
- D4 lists connected platforms only; an expired account (TikTok in the fixtures) stays selectable and is flagged by the D8 check.
- The caption is an `AppTextField` with a "Caption" label (the mock-up shows plain text).
- D6 frames are 52 dp wide and scroll under 412 dp, to keep 48 dp tap targets.

2026-11-28 · #26 · Composer part 3: D5 text per platform (YouTube title and description, reset) and D11 caption variants · Decisions:
- A platform text equal to the main caption, without a title, is not kept as a change.
- D11 on a plan without variants offers "See plans" (H2) instead of the list.

2026-11-28 · #28 · Composer part 4: D8 platform check with fixes, D9/D10 schedule sheet, D13 scheduled, H3 on the monthly limit; every composer route is real · Decisions:
- "Continue with N platforms" drops the platforms with a problem, then asks When if no time is set.
- A D8 row shows its platform's first problem (sign-in before TikTok privacy).
- The schedule sheet proposes an hour from now on the next quarter; the day strip starts today (the mock-up shows a Mon–Sun week); 15-minute steps.
- D13 splits automatic and assisted platforms from each account's mode.

2026-11-28 · #30 · Calendar: E1 day, E2 week, E3 empty day, E4 reschedule, edit or cancel · Decisions:
- A post appears once per day, at its earliest target time that day; drafts never appear.
- "Assisted · <platform>" when every platform of a scheduled post publishes assisted (capability table).
- Only posts that can still change (every target scheduled) open E4; the others open F3/F4.
- Reschedule reuses the composer's When sheet (exported from the composer barrel).

2026-11-28 · #32 · G2 assisted posting and G3 assisted delete; G1 requested from A (#31) · Decisions:
- The checklist can be ticked by hand; "Open <platform>" ticks the steps it does (caption copied, app opened).
- G2 opens the platform's home (`platformHomeUri`); G3 opens the post's own link when known.
- G1 needs flutter_local_notifications and Android setup (A's area); the fakes' `triggerAssistedReminder` already drives the flow.

2026-11-28 · #40 · Phase 3 QA: sweep of every B screen (6 scenarios × 360/412 dp × light/dark × text 1.0/1.3, through the real app) and one end-to-end flow (compose → schedule → calendar → library → edit → delete → assisted delete) · Findings:
- No exceptions, overflows or placeholders in any combination.
- For A: snackbars cover pinned bottom actions for about 4 s (e.g. "Delete everywhere" after edit everywhere); suggested `SnackBarBehavior.floating` above the pinned buttons.
- Still open: G1 notification (#31, needs A's dependency and Android setup).

2026-11-28 · #44 · Review fixes across B screens (each confirmed by a failing test first) · Decisions:
- D1, D2 and D4 × save a draft when there is a video and leave the composer (root navigator; home when nothing is below). Leaving mid-upload cancels the upload.
- D8 asks When first (for the ready platforms, also for a time no longer in the future); dismissing it changes nothing.
- Platform texts still equal to the main caption follow its edits; D5 fields follow outside changes (D11 "Use", Reset).
- Resuming a draft replaces the composer screens (`go`), so no stale D4 stays underneath.
- Default platforms apply until the creator chooses (toggle, check fix, resumed draft).
- F5 shows Title only for posts on YouTube.
- F4's retry icon reconnects first for an expired sign-in. The fake stays permissive until B3 does the same (#43). Resolved in #49.
- G2/G3 leave to home when opened on their own.

2026-11-28 · #49 · The fake `retry` refuses a platform whose account is signed out, now that B3 (#46) and F4 (#44) reconnect first (closes the loop on #43).

2026-11-28 · #51 · G1 assisted notification (`AssistedReminderListener`, `LocalReminderNotifications`) · Decisions:
- G1 only when H4's assisted switch is on; if the preferences can't be read it still shows (the creator's only cue).
- The permission is asked just before the first reminder, not at start.
- Both actions open the app (in-memory fakes, no background isolate).
- A tap pushes G2 with the caption step ticked (`AssistedEntry` as `extra`); "Open" pushes G2 first, then opens the platform.
- The notification is cancelled once the target no longer waits.
- A cold-start tap opens G2 through the launch details.
- Waiting for A to wire the listener in `MaterialApp.router`'s builder (#31). Resolved: A wired it in #53 (#54).

2026-11-28 · #54 · G1 flow test pumps the real `PushItApp` (A wired the listener in #53, #31 closed). All B screens D1–D13, E1–E4, F1–F7 and G1–G3 are done.

2026-11-28 · #56 · From A's device run (#55; 7/8 pass) · Decisions:
- Deviation: F3 gives a platform waiting for the creator a trailing "Post on {platform}" icon button to G2 (like link and retry, and F7's button to G3). Without it, a dismissed G1 or H4's assisted switch off left no way to post. SCREENS.md does not specify it.
- G1 cold start: the listener waits for the first posts, so the caption is copied.
- Step 7 (G2 lost behind sign-in after a cold start) is A's router fix, option (a).

2026-11-29 · #58 · G1 checked on a device by A (#55): all 8 steps pass on an Android 15 emulator, the cold start included (B's #56 + A's #57). Agent B's scope (domain, fakes, D1–D13, E1–E4, F1–F7, G1–G3, QA) is complete. Note: A's `test/app/cold_start_reminder_test.dart` imports `test/features/assisted/helpers/fake_reminder_notifications.dart`; keep that helper's API stable.

2026-11-29 · #62 · Review pass (#60): the QA sweep no longer checks for `PlaceholderPage`, so A could remove it (A3, #70).

2026-11-29 · #64 · Review pass (#60): `PostStatusLabels` (library barrel) gives library and calendar one `whenLabel`, `publishingLabel` and `failedOnLabel`; 8 duplicate ARB keys removed · Decisions:
- The status-line day form has no comma ("today 13:30", F1 and E4), unlike `DateLabels` ("today, 19:00", C5), so `libraryWhenToday`, `libraryWhenTomorrow` and `libraryWhenYesterday` stay.
- Calendar now says "yesterday 23:30" like the library, where it printed a date (only for a time that passed while the app was open).

2026-11-29 · #65 · Review pass (#60): `composerUploadRetry` and `composerVariantsClose` use `commonRetry` and `commonClose`. `libraryDetailRetry` ("Retry") stays: F7's action, not I3's "Try again".

2026-11-29 · #66 · Review pass (#60): B's 13 cubit call sites use A's `AppFailure.from` (A1, #61).

2026-11-29 · #71 · Review pass (#60): all nine B cubits that listen own their subscriptions with A's `CubitSubscriptions` (A4, #67); the three load-once cubits use `take(1)` · Decisions:
- Not `cancelOnError`: it reports the error only after the cancel future completes, which never happens on the fakes in widget tests (the same reason `Stream.first` hangs there).

2026-11-29 · #72 · Review pass (#60): A's `BottomActionBar` (A2, #63) replaces the footer copied in 12 views (D1–D8, F3–F7, G2/G3).

2026-11-29 · #74 · Review pass (#60): `PostLoadView` (F3, F5, F6) and `NewPostTopBar` (D1–D4) · Decisions:
- Not extracted, as only coincidentally alike: the `ListView` page skeleton of D5, D7 and D8, F6/F7's intro over a card, and the small sub-coloured hint text.

2026-11-29 · #78 · Review pass (#60), my review of domain, data and D–G · Decisions:
- The fake `schedule` refuses a draft that fails D8's platform check (DOMAIN.md: every fake enforces every rule); the UI already drops those platforms.
- No logic left in widgets: `firstFailedTarget`, `totalsToShow`, `needsReconnect`, `isAssistedOn`, `EditEverywhereState.appliedCount`, and `platformOfIssue` for the two issue-to-platform switches.
- `FakeConnectivityRepository.setOnline` is a test hook for A's router test, not the Developer menu's; its `// ignore:` stays while that test calls it.
- Kept both `GalleryItem` (a file on the device) and `VideoAsset` (an uploaded video) though their fields match: an asset can come from another device (G2's fixture), so neither wraps the other, and they will diverge with a backend (local URI vs remote key).

2026-11-29 · #79 · Debug pass (#60), A's #75 patterns on B's side · Decisions:
- E4 names why reschedule or cancel failed: "Publishing has started…" only for a `ValidationFailure`, else "That did not work. Try again." (`calendarActionFailedOther`).
- Eight cubit actions return once the cubit is closed (G2, E4, F3/F4, F5, D1, D11, the composer's schedule and close-save); leaving mid-action threw "Cannot emit new states after calling close".
- No stale-snapshot rollback, `listen` without `onError`, stuck busy flag or uncancelled timer found in B's code.

2026-11-29 · #80 · Review pass (#60): A's `AppSpacing.pageBody` (#69) replaces the page body padding copied in 10 B views. My side of #60 is done.

2026-11-30 · #83 · Deleted the unused `FakeConnectivityRepository.setOnline` and its `// ignore:`, the last one outside generated code (#82; A's router test uses its own double since #81).

2026-12-02 · #86 · Cleanup (#84): deleted `Plan.hasUnlimitedPosts` and `PlatformCapability.canEditAfterPosting`, which only tests used.

2026-12-02 · #87 · Cleanup (#84): every platform's video limit checked and sourced in `rules/video_limits.dart` · Decisions:
- Changed: Instagram 3 to 15 min, Bluesky 3 to 10 min, X 2:20 to 20 min. Facebook, YouTube, TikTok, Threads and LinkedIn stay.
- LinkedIn's official pages disagree (10 or 30 min); kept the lower. Bluesky's limit comes from its app's source code.
- For the backend: TikTok's limit is per creator (`creator_info`), and Bluesky's 300 MB is 300,000,000 bytes, below `maxVideoSizeBytes`.

2026-12-02 · #88 · Cleanup (#84): B's repeated messages use `commonActionFailed` and `commonSeePlans` (#85); four keys deleted · Decisions:
- Kept: the "scrolling body, then `BottomActionBar`" layout in 8 views. It is the same thing in three features, so a shared widget would belong in `lib/core` (A's). No longer kept: A added `FooterPageBody` (#90), used since #92.

2026-12-02 · #92 · Cleanup (#84, item 5): A's `FooterPageBody` (#90) in B's eight pages with a scrolling body over a `BottomActionBar`. The four other composer pages with a footer have a different body and stay.

2026-12-03 · #98 · Backend phase 0 (#95): remote-ready contracts: `GalleryItem.uri`, `PushTokenRepository` with its fake and `Dependencies.pushTokens`, `maxVideoSizeBytes` = 300,000,000 · Decisions:
- `GalleryItem.uri` is a `String`: `Uri` has no `const` constructor, and the fixtures are `const`.
- Megabytes are 1,000,000 bytes in the composer and the fixtures. Otherwise the limit would read "286 MB", and the "Studio tour" fixture would be over it.
- One line in A's `app_router_test.dart`, approved in #96.

2026-12-03 · #108 · Backend phase 0 (#95): the media, posts and captions contract (`docs/API.md` §4.5–§4.7), 13 examples and 64 shared cases, each run against `lib/domain/rules` · Decisions:
- `GET posts` returns `{ids, posts, as_of}`: `ids` lists every post, so the app learns about cancelled and deleted ones without the server remembering them.
- `GET …/deletion` answers for 24 hours after the post is gone, so the last poll can show every step `removed`.
- Stricter than the fakes: a target still `scheduled` is removed at once in a deletion; `PUT drafts` refuses a post that is not a draft; `POST posts` ignores a `draft_id` that is not a draft; snooze checks the status and the delay; edit needs a field.

2026-12-03 · #110 · Backend phase 1 (#95): `pushit/platforms`: the `PlatformAdapter` protocol, the capability and video-limit twins, the registry, and a sandbox for every platform · Decisions:
- The sandbox keeps its posts in Redis, so every process sees them, and publishes twice when asked twice: publishing must call `exists()` before a retry.
- `Credentials` lives in `platforms`; A's `accounts` imports it (#106).
- Open: the registry must refuse the sandbox in production (Phase 3 or 4).

2026-12-03 · #116 · B7, part 1 (#95): `RemotePostsRepository` and `RemoteCaptionSuggestionsRepository` · Decisions:
- An answer older than a change is ignored, and posts missing from `ids` are dropped.
- A schedule request whose answer was lost keeps its `Idempotency-Key` for the next try of the same draft.
- The cache is emptied when another user signs in, so the repository takes `auth.watchUser()`.
- `Dependencies.remote` waits for B3: before that, every post screen would show an error.

2026-12-03 · #129 · Fix for #118: D8 reports a failed reconnect once (`ComposerState.reconnectFailure`), and a closed sign-in page (`CanceledFailure`) shows nothing on D8 and F4; F4 does not retry after it.

2026-12-03 · #132 · B3, part 1 (#95): `posts/rules.py`, the server twins of the platform check, the schedule check, rescheduling and the post status, run on the shared cases.

2026-12-03 · #134 · B2 (#95): `media`, the five upload endpoints, `ffprobe`, the hourly cleanup and the deletion of stored files · Decisions:
- A part's signed link takes exactly that part's length. moto does not verify signatures: to check on R2 (Phase 3).
- `DELETE` after `complete` keeps the video, since a post may use it.
- `complete` can be repeated, also after a crash between joining the parts and saving the video.
