# Domain — pushIt MVP

Owner: **Agent B** (`lib/domain`, `lib/data`). Agent A consumes these contracts and requests changes with an issue labelled `for-agent-b`. Any change to an interface is its own PR, `feat(domain): …`, and the progress file notes the change.

## 1. Domain contract (`lib/domain`, pure Dart, never imports Flutter)

All entities are `@immutable`, with `final` fields, a `const` constructor, `Equatable` and `copyWith`, and expose lists as unmodifiable. Entities hold data, never display text.

**Enums:**
```dart
enum PlatformId { youtube, instagram, tiktok, facebook, threads, linkedin, bluesky, x }
enum AccountMode { automatic, assisted }
enum AccountHealth { connected, expiringSoon, expired }
enum PlanTier { free, pro, studio }
enum BillingPeriod { monthly, yearly }
enum TargetStatus { scheduled, uploading, processing, published, failed, awaitingUser, removed }
enum TargetFailureReason { signInExpired, rejectedByPlatform, network, unknown } // why a target failed
enum PostStatus { draft, scheduled, publishing, published, partiallyFailed, failed } // derived from targets
enum TikTokPrivacy { everyone, friends, followers, onlyMe } // nullable field: null = not chosen yet; followers: a private account's
enum ActivityKind { published, failed, reconnectNeeded, assistedReminder, assistedConfirmed }
enum FeedbackKind { problem, idea, other }
enum DeleteMethod { automatic, assisted }
enum DeletionOutcome { pending, removed, awaitingUser, failed }
enum EditOutcome { applied, notSupported, failed }
```

**Entities:**
```
User(id, name, email, isEmailVerified)
ConnectedAccount(id, platform, handle, label, accountType, mode, health, signInExpiresAt?)
GalleryItem(id, uri, fileName, duration?, sizeBytes, width?, height?)  // uri: the local file, content:// or file:// (a String, so items stay const); duration, width, height: null when the picker doesn't give them (Android's never does); the server measures them after upload (VideoAsset)
VideoAsset(id, fileName, duration, sizeBytes, width, height, frames = [])  // frames: the stills the server cut (cover choices of D6), in time order; none in the fake scenarios
VideoFrame(at, url)                                  // a JPEG link, signed for 7 days (docs/API.md §4.5)
TikTokSettings(privacy?, allowComments = false, allowDuet = false, allowStitch = false, isCommercial = false, yourBrand = false, brandedContent = false)  // the kinds count only while isCommercial
TikTokCreator(username, nickname, privacyOptions, maxDuration?, commentsOff = false, duetOff = false, stitchOff = false)
PlatformCopy(platform, title?, text)                 // per-platform text override; title: only on posts saved before 0.3.6, when YouTube's title lived there
PostStats(views, likes, comments, refreshedAt)
PostTarget(platform, accountId?, scheduledAt?, status, url?, stats?, failureReason?)
Post(id, video, givenTitle = '', caption, copies, coverAt, tiktok?, targets, isDraft, createdAt, updatedAt)
     derived: title (givenTitle, else an older post's YouTube copy title, else the caption's first line), status, nextScheduledAt, totals (PostStats summed over targets, removed ones left out), coverFrame (video.frameAt(coverAt): the frame at the cover, else the last before it, else the first)
PostDraft(video?, title = '', caption, platforms, copies, coverAt, tiktok, schedule?)  // title: at most maxTitleLength (100); YouTube needs one, other platforms get the caption only
sealed ScheduleChoice: SameTime(DateTime at) | PerPlatform(Map<PlatformId, DateTime> times)
sealed PlatformCheckIssue: DurationTooLong(platform, limit, actual) | CaptionTooLong(platform, limit, actual) | FileTooLarge(limitBytes, actualBytes)
                          | PrivacyNotChosen() | CommercialKindNotChosen() | NotConnected(platform) | PaidPlanRequired(platform)
sealed UploadProgress: Uploading(sentBytes, totalBytes) | Paused(sentBytes, totalBytes)
                      | UploadFailed() | Uploaded(VideoAsset)
EditResult(platform, outcome)
DeletionStep(platform, method, outcome)
Plan(tier, monthlyPriceUsd, yearlyPriceUsd, accountLimit, monthlyPostLimit?, hasStatistics, hasX, hasCaptionVariants)
Subscription(plan, period?, renewsOn?)
Usage(postsThisMonth, connectedAccounts, resetsOn)
ActivityItem(id, kind, occurredAt, postId?, postTitle?, platform?, platformCount?)
NotificationPreferences(published, failed, reconnectReminders, assisted, weeklyPlan)
Referral(code, joinedCount, monthsEarned)
CaptionSuggestion(platform, text)
```

**Repository interfaces** (`abstract interface class`; methods return a `Future` or a `Stream` and throw `AppFailure`):
```
AuthRepository: watchUser(), signIn(email, password), signInWithGoogle(), register(name, email, password),
                resendVerification(), sendPasswordReset(email), signOut(), deleteAccount()
AccountsRepository: watchAccounts(), connect(platform, mode), reconnect(accountId), disconnect(accountId), tiktokCreator(accountId)
MediaRepository: pickVideo() -> GalleryItem?, upload(galleryItemId) -> Stream<UploadProgress>, pause(), resume(), cancel()
PostsRepository: watchPosts(), watchPost(id), saveDraft(draft, {draftId}), discardDraft(id),
                 schedule(draft, {draftId}) -> Post, reschedule(postId, ScheduleChoice), cancel(postId),
                 retry(postId, platform), editEverywhere(postId, {title, caption}) -> List<EditResult>,
                 deleteEverywhere(postId) -> Stream<List<DeletionStep>>,
                 confirmAssisted(postId, platform), snoozeAssisted(postId, platform, Duration)
CaptionSuggestionsRepository: suggest(caption, platforms) -> List<CaptionSuggestion>
ActivityRepository: watchActivity()
SubscriptionRepository: watchSubscription(), watchUsage(), plans(), purchase(tier, period)
NotificationSettingsRepository: load(), save(preferences)
ReferralRepository: referral()
FeedbackRepository: send(kind, message, includeDeviceDetails)
ConnectivityRepository: watchOnline() -> Stream<bool>
PushTokenRepository: register(token)   // the device's FCM token; Dependencies.pushTokens, the fake keeps lastToken
AssistedVideoRepository: keep(videoId, filePath), has(videoId), keepOnly(videoIds), clear(),
                         open(platform, {videoId, caption}) -> OpenedWith (app | shareSheet | platformHome),
                         openPage(platform, page)   // G3's link to the video, in the platform's app, in its own task
                         // the phone's copy of each uploaded video, for assisted posting (G2); best effort
```
`AppFailure` (sealed, in `lib/core`, written by A): `NetworkFailure`, `NotFoundFailure`, `LimitReachedFailure`, `ValidationFailure`, `CanceledFailure`, `UnknownFailure`. Cubits catch these and map them to state. `CanceledFailure` means the creator backed out (closed the sign-in browser of a connection): a cubit stops and shows nothing.

## 2. Business rules (`lib/domain/rules`, pure functions, unit-tested first)

**Platform capabilities** (from the spec):

| Platform | Publish | Delete | Edit after posting |
|---|---|---|---|
| YouTube | automatic | automatic | title, description |
| Instagram | automatic | automatic | no |
| Facebook Page | automatic | automatic | caption |
| TikTok | automatic (until TikTok's audit: "Only me" posts, private accounts) | **assisted** (the API has no delete) | no; and no numbers |
| Threads | automatic | automatic | no |
| LinkedIn | automatic | automatic | text |
| Bluesky | automatic | automatic | no |
| X | automatic, **Pro or Studio only** | automatic | no |

**Video limits:**
- 300,000,000 bytes maximum file size (Bluesky's limit, the strictest; v1 default in `docs/API.md` §6). Sizes are shown in decimal megabytes, so the app still says 300 MB.
- Facebook Reels: 90 s maximum.
- Every platform's maximum duration is in `lib/domain/rules/video_limits.dart`, each with its official source, checked on 2 Dec 2026 (#87). YouTube 3 min, Instagram 15 min, TikTok 10 min (the API's maximum; each creator's own limit comes from `creator_info`), Threads 5 min, LinkedIn 10 min, Bluesky 10 min, X 20 min.

**Caption limits:** the longest text each platform takes, in Unicode code points, is in `lib/domain/rules/caption_limits.dart`, each with its source, checked on 28 Dec 2026. YouTube 5,000, Instagram and TikTok 2,200, Facebook 63,206, Threads 500, LinkedIn 3,000, Bluesky 300, X 280. D8 blocks a platform whose text (its own copy, or the shared caption) is longer.

**Plans:**

| Plan | Price | Accounts | Videos a month | Extras |
|---|---|---|---|---|
| Free | $0 | 3 | 10 | — |
| Pro | $6 a month or $48 a year | 10 | unlimited | statistics, X, caption variants |
| Studio | $15 a month or $120 a year | 30 | unlimited | several brands |

**TikTok:**
- Privacy must be chosen; there is no default.
- Comments, Duet and Stitch are off until switched on.
- Commercial content disclosure is a switch.

**Schedule:**
- One time for all platforms, or a time per platform.
- Reschedule and cancel are allowed only until publishing starts.

**Post status** is derived from the targets, for example:
- every target published → `published`
- some failed and some published → `partiallyFailed`

**Platform check (D8):** `check(draft, accounts, plan)` returns a `List<PlatformCheckIssue>`. An empty list means ready. When the picked video's duration is unknown, the check uses the uploaded `VideoAsset`'s duration, which the server probes.

**Picking a video (D1):** `pickVideo()` opens Android's photo picker and returns `null` when the creator closes it without choosing. The app asks for no media permission: Google Play sends apps that pick a file now and then to the system picker, and `READ_MEDIA_VIDEO` would need a declaration Play may refuse (#130).

## 3. Fake data (`lib/data/fake`)

- **Fixtures** match the sample data in the designs:
  - user "Lyes B."
  - accounts: YouTube "Lyes makes" (automatic), Instagram "@lyes.makes" (assisted), Facebook "Lyes makes, Page" (automatic), TikTok "@lyes.makes" (session expired)
  - posts: "Studio tour, part 2" (1:42, scheduled today 19:00 on YouTube, Instagram, TikTok), "Mic test" (failed on TikTok, today 13:30), "Morning b-roll" (published 09:00, 8 204 views), "Behind the desk" (assisted, Instagram)
  - drafts: "Unboxing the lav mic", "Q&A, short cut"
- **Times** are relative to the injected `Clock`. The test clock is fixed at **Thu 12 Nov 2026, 15:48**, so the next post reads "in 3 h 12 min".
- **Consistency:** make the fixtures internally consistent. Where the mock-ups disagree with each other, the data wins; log each decision in `docs/progress/agent-b.md`.
- **Scenarios** (`--dart-define=SCENARIO=<name>`, or the debug Developer menu A builds):

| Scenario | What it shows |
|---|---|
| `populated` (default) | Pro plan, 4 of 10 accounts, the posts and drafts above |
| `firstUse` | Signed in, no accounts, no posts: B2, F2, E3 and the empty lists |
| `freeLimit` | Free plan, 3 of 3 accounts, 10 of 10 videos: H1's usage bar, H3 when scheduling, C6 |
| `offline` | `ConnectivityRepository` emits `false` and the data is cached: I1 |
| `error` | List loads throw `NetworkFailure`: I3 |
| `slow` | Two seconds of latency on every call: I2 skeletons |

- **Simulations:**
  - latency
  - upload progress, with pause, resume and cancel
  - per-platform deletion progress: TikTok waits for the user (`awaitingUser`)
  - edit results: platforms that cannot be edited return `notSupported`
- **Wiring:** you own `lib/data/dependencies.dart`. It holds the `Dependencies` class (one `final` field per repository interface, plus `Clock`) and the named constructor `Dependencies.fake(scenario: …, clock: …)`, which builds every fake. A's `main.dart` and `app.dart` only consume it. Every fake gets tests under every scenario.

## 4. Feature use cases owned by Agent A (pure Dart, in `features/<x>/domain`)

| Use case | Feature | What it computes |
|---|---|---|
| `validateEmail`, `validatePassword` (minimum 8 characters), `validateName` | auth | Form validation results (enums, not text) |
| `BuildDashboard` | home | Next scheduled post and the countdown `Duration` from `Clock`; last-7-days totals from post stats; accounts needing reconnection; first-use flag |
| `GroupActivityByDay` | activity | Activity items grouped into today, yesterday and earlier |
| `UsageSummary` | plans / settings | Usage against plan limits, and the plan card's progress (H1) |
