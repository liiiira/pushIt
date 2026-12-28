# API — the contract between `backend/` and `lib/data/remote/`

- **Conventions (§1–§3):** Agent A.
- **Each domain's endpoint section (§4):** the owner of that domain, finalised in its Phase 1 contract PR (`docs/PLAN.md` §Backend phase).
- **Changes:** any change to a section is its own PR. A change to the other agent's section is requested in an issue.
- **The OpenAPI schema `backend/openapi.yaml`** is generated from the code and must match this file.

## 1. Conventions

**Requests**
- Base path: `/api/v1/`. Every endpoint except sign-in, registration, refresh, password reset, the health check and the web pages needs `Authorization: Bearer <access token>`.
- JSON keys are `snake_case`.

**Values**
- **Enum values are the Dart enum names**, for example `awaitingUser`, `partiallyFailed`, `onlyMe`, `expiringSoon`.
  - Dart decodes them with `Enum.values.asNameMap()`.
  - Python `TextChoices` use the same strings.
  - No mapping table on either side.
- **Times** are ISO 8601 in UTC with a `Z` (`2026-11-12T14:48:00Z`). The app converts them to local time.
- **Durations** are whole milliseconds, in fields ending in `_ms` (`duration_ms`, `cover_at_ms`, `delay_ms`).
- **Ids** are UUID strings.

**Lists and polling**
- Lists are returned whole while they are small. Paginated lists use `?cursor=`.
- The posts list accepts `?updated_since=` for cheap polling.

**Idempotency:** `POST posts` (schedule) takes an `Idempotency-Key` header. Repeating the request with the same key returns the first result.

**Time zone:** "this month" (video limit, `resets_on`) is the user's month, in the IANA time zone the app sends at registration and whenever it changes (`time_zone`, for example `Africa/Algiers`).

## 2. Errors

Every error uses one envelope:

```json
{"error": {"code": "validation", "message": "For logs, never shown to the user.", "fields": {"email": ["invalid"]}}}
```

`fields` maps each refused field to codes, never sentences:
- DRF's own (`required`, `invalid`, `invalid_choice`, `max_length`, …), or pushIt's, given with each endpoint below.
- A list or a nested object (`platforms`, `copies`) gives each of its codes once.
- An error that belongs to no field is under `non_field_errors`.

The app maps it to `AppFailure`. `AppFailure` has no payload, so `message` and `fields` are for logs only.

| Response | `AppFailure` |
|---|---|
| No response: no connection, timeout, DNS or TLS failure | `NetworkFailure` |
| `404`, code `not_found` | `NotFoundFailure` |
| `403`, code `limit_reached`: account limit, videos this month, or a plan feature (X, caption variants) | `LimitReachedFailure` |
| `400`, code `validation` | `ValidationFailure` |
| `401` | Refresh the access token once and repeat the request. If the refresh fails, or there are no tokens left to refresh, clear the tokens; `watchUser` emits `null`. |
| `429`, code `throttled`: `auth/verification/resend` again within 60 s, an 11th `feedback` within an hour, a 21st request a minute from one address to `auth/register`, `auth/token`, `auth/google` and `auth/password-reset` together, or `auth/token` for an email after 10 wrong passwords in 15 minutes | `UnknownFailure`; the app's own 60 s cooldown keeps the first from happening |
| `5xx` or anything else | `UnknownFailure(cause)` |

`watchUser` never emits an error. It starts from the user stored on the device, because `AppAccessNotifier` treats an error as signed out.

## 3. Live data on the app

Each `watch…` stream is a cache in the remote repository. It refreshes:
- on the first listen
- after each change made through the repository
- when the app comes back to the foreground
- on an FCM data message
- every few seconds while a target is publishing or a deletion is running

The `RefreshBus` (Agent A, `lib/data/remote/http/`) carries the foreground and push signals to every remote repository.

`deleteEverywhere` starts the deletion job, then polls it until no step is `pending` or `awaitingUser`. Each poll emits the full step list.

## 4. Endpoints

The tables below are the proposal from the backend plan. Each owner finalises its section, with one example file per response in `docs/api/examples/`.

### 4.1 Auth and user (A, `AuthRepository`)

| Method and path | Body or result | Notes |
|---|---|---|
| `POST auth/register` | `{name, email, password, time_zone, referral_code?}` → `201` tokens + user | Validation: empty name, invalid email, password under 8 characters, unknown IANA time zone, email taken (in any case). Sends the verification email; an email provider that fails doesn't fail the request (the app offers resend). `referral_code`: see §4.3, Referral. |
| `POST auth/token` | `{email, password}` → tokens + user | A wrong pair → `validation`, field `password`, code `mismatch`, whichever of the two is wrong. After 10 wrong passwords for an email (in any case), counted from the first, every try for it is `429 throttled` for 15 minutes, even with the right password; signing in clears the count. |
| `POST auth/token/refresh` | `{refresh}` → `{access, refresh}` | Rotates: the used refresh token then answers `401`. Access tokens last 15 minutes, refresh tokens 30 days. |
| `POST auth/google` | `{id_token, time_zone, referral_code?}` → `200` tokens + user | The ID token must be for one of the server's `GOOGLE_CLIENT_IDS`, with an email Google verified. A new email creates a verified account with no password, in `time_zone`. An existing account that never verified its email loses its password and is signed out everywhere. Otherwise → `validation`: field `id_token` (`invalid`, `unverified_email`, `deactivated`, or `unavailable` when the server has no client ids), or field `time_zone` for a new account. `referral_code` counts only when this sign-in creates the account (§4.3). |
| `POST auth/sign-out` | `{refresh, fcm_token?}` → `204` | No access token needed: the refresh token is the credential (refreshing first would rotate it). Blacklists it; an invalid one is ignored. The app signs out on the device first and sends this after, so neither the network nor the phone's storage keeps it signed in. With `fcm_token`, the refresh token's owner stops getting pushes on this device (§4.4, Push). |
| `POST auth/verification/resend` | — → `204` | Sends nothing once verified. Again within 60 s → `429 throttled`; the app waits 60 s too. |
| `POST auth/password-reset` | `{email}` → `204` | Always `204`, whether or not the email exists. At most one email per address per minute. |
| `GET me` | → user `{id, name, email, is_email_verified}` | |
| `PATCH me` | `{time_zone}` → user | An unknown IANA time zone → `validation` |
| `DELETE me` | — | Deletes the account, its videos, posts and tokens (spec F1, R12) |
| Web pages | `GET /verify-email/<uid>/<token>/`; `GET` and `POST {password}` `/reset-password/<uid>/<token>/` | Server-rendered pages opened from the emails, outside `/api/v1/`. Each link works once; a new password signs the user out everywhere. |

### 4.2 Connected accounts (A, `AccountsRepository`)

| Method and path | Body or result | Notes | Example |
|---|---|---|---|
| `GET accounts` | → `200` list of `{id, platform, handle, label, account_type, mode, health, sign_in_expires_at}` | In connection order. Never the tokens (spec R7). | `accounts_list` |
| `POST accounts/connect` | `{platform, mode}` → `200 {authorization_url}` (automatic) or `201` the account (assisted) | Checks below. In v1 a platform has one account: connecting it again replaces it. | `accounts_connect`, `accounts_connect_assisted` |
| `POST accounts/{id}/reconnect` | → `200 {authorization_url}` | An assisted account has no sign-in to renew → `validation`, field `id`, code `assisted`. A platform with no adapter on this server → `validation`, field `platform`, as for `connect`. | `accounts_connect` |
| `POST accounts/oauth/complete` | `{result}` → `200` the account | Ends the browser round trip below. | `accounts_oauth_complete` |
| `GET accounts/{id}/tiktok` | → `200 {username, nickname, privacy_options, comments_off, duet_off, stitch_off, max_duration_ms}` | What a TikTok account may post now, read from TikTok each time (D7). Not TikTok → `validation`, field `id`, code `not_tiktok`. Assisted → field `account`, code `no_sign_in`. TikTok's refusal → field `account`, its reason (`signInExpired`, `network`, `rejectedByPlatform`, `unknown`); on `signInExpired` the account now shows as expired, unless its sign-in could be renewed. Until TikTok audits pushIt, `privacy_options` is `["onlyMe"]`. `max_duration_ms` is `null` when TikTok names no longest video; `nickname` is the username when the account has none. | `accounts_tiktok` |
| `DELETE accounts/{id}` | → `204` | Revokes the tokens after the delete; a platform outage never blocks it. | — |

Another user's account is `not_found`.

**`connect` checks, in this order.** A request that can never work is refused before any plan rule, so the app never offers an upgrade for it.
1. A platform with no adapter on this server (no real adapter yet, and the sandbox off, as in production; docs/BACKEND.md §5) → `validation`, field `platform`.
2. `automatic` on a platform that is assisted only (`publish_method`, `docs/api/cases/capabilities.json`; none since TikTok's adapter) → `validation`, field `mode`.
3. A platform that needs a paid plan (X) on Free → `limit_reached`.
4. The plan's account limit, counting the user's accounts on *other* platforms, expired ones included → `limit_reached`.

**Assisted.** The account is added without signing in: `handle` is `""` and `label` is the platform's name. Replacing an automatic account revokes its tokens.

**The browser round trip (automatic connect and reconnect).**
1. The app opens `authorization_url` in the browser. On the sandbox it is a consent page with Approve and Deny. For Bluesky it is pushIt's page `/oauth/bluesky/sign-in`, which asks for the handle and an app password and acts as Bluesky's consent page (`docs/BACKEND.md` §5).
2. The platform sends the browser to `GET oauth/<platform>/callback`. TikTok sends it to a public forwarding page instead (`TIKTOK_REDIRECT_URI`), which passes its answer on to that callback (`docs/BACKEND.md` §5). It links nothing: it redirects back into the app with
   - `pushit://oauth?result=<result>`: approved, or
   - `pushit://oauth?error=<code>`, where the code is `denied` (the creator refused) or `expired` (more than 10 minutes, or the link was already used).
3. The app sends `POST accounts/oauth/complete {result}` → `200` the account (`accounts_oauth_complete`).
   - The server exchanges the code, checks the account limit again (`limit_reached`) and saves the account.
   - A result works once, within 5 minutes, and only for the user who started the connection. Any other case is `validation`, field `result`: `expired`, or `rejected` when the platform refuses the sign-in.

**Why two steps.** The callback has no signed-in caller. Anyone who starts a connection knows its `state` and could send the consent link to someone else. If the callback linked the account, the account would land on the wrong user. The `result` reaches only the device that approved, and only the user who started the attempt can use it.

The server keeps the PKCE verifier and the exact `redirect_uri` (`OAUTH_REDIRECT_BASE_URL/oauth/<platform>/callback`). Each attempt works once.

**Known limit, to close before a public server gets a real platform's keys** (YouTube's and Instagram's are only on a developer's machine so far). Any app on the device can declare the `pushit://` scheme. One that does could read the `result`, and the user who started the attempt could then finish it. The callback must then return through a verified Android App Link (`https://` with `autoVerify`) instead. The sandbox is not affected.

`health` is computed by the server: `expired` once `sign_in_expires_at` has passed, `expiringSoon` within 7 days of it, else `connected` (no expiry counts as connected). The server renews a sign-in before it shows as expiring. A platform that refuses a call as signed out, before that date or with none known, has its sign-in renewed at once; if it won't renew, the sign-in ends then and `sign_in_expires_at` becomes that moment. When the server cannot renew one, the activity screen gets one `reconnectNeeded` item for that account's platform, with a push (`docs/BACKEND.md`, Accounts). An `expired` account fails its automatic targets with `signInExpired`.

### 4.3 Plans, subscription, usage, referral (A, `SubscriptionRepository`, `ReferralRepository`)

| Method and path | Body or result | Example |
|---|---|---|
| `GET plans` | → list of `{tier, monthly_price_usd, yearly_price_usd, account_limit, monthly_post_limit (null = unlimited), has_statistics, has_x, has_caption_variants}`, as in `docs/api/cases/plans.json` | — |
| `GET subscription` | → `{plan, period, renews_on}`. `plan` is the plan object above. On Free, `period` and `renews_on` are null; during a referral credit, see Referral. | `billing_subscription` |
| `GET usage` | → `{posts_this_month, connected_accounts, resets_on}` | `billing_usage` |
| `POST billing/purchases` | `{product_id, purchase_token}` → `201` the subscription | `billing_subscription` |
| `GET referral` | → `{code, joined_count, months_earned}` | `billing_referral` |

**Purchases**
- A product id names a tier and a period (`docs/api/cases/products.json`). Any other id is `validation`, field `product_id`.
- **Verification:** the server verifies the token with Google Play, and stores it. A token belongs to one creator. The same creator sending it again restores the plan; a token already linked to someone else is `validation`, field `purchase_token`.
- **Sandbox:** with `BILLING_SANDBOX` on, a token that starts with `sandbox-` is accepted without Google Play and lasts one period. The setting is on in dev and tests, off unless set, and production refuses to start with it.
  - Until Google Play verification is wired (Phase 3), every other token is `validation`, field `purchase_token`.
- **Lapsing:** a paid plan counts until `renews_on`, plus 3 days of grace, in the creator's time zone. After that they are on Free until a renewal arrives. A paid plan with no `renews_on` (granted by hand) does not lapse.
- **Leaving a paid plan** happens in the Play Store's subscription settings, not through this API.
- **The path is intended.** `billing/purchases` sits under `billing/`, beside the top-level reads (`plans`, `subscription`, `usage`, `referral`). Moving it would change the contract, so it waits for a new API version.

**Usage**
- `posts_this_month` counts the videos of the creator's month, in their time zone. `resets_on` is the first day of the next one.
- `connected_accounts` counts every account, expired ones included, as the account limit does.

**Referral** (H5: "When another creator signs up with it, you each get one month of Pro.")
- **The code:** every creator has one, made the first time they open it: up to 4 letters of their name, then 4 characters without 0, O, 1 or I. For example, `LYES-4F2K`. Names without 2 Latin letters get `PUSH-…`.
- **Joining:** `auth/register` takes an optional `referral_code`, and so does `auth/google` when it creates the account.
  - Case and spaces don't matter.
  - An unknown code is ignored and never blocks a sign-up.
  - A creator can't use their own code, and joins with one code, set once.
- **The credit:** when the new creator's email is verified, each of the two gets 30 days of Pro. The email can be verified by the link, or through Google; a first Google sign-in is verified at once.
  - Each referral counts once.
  - A credit extends any credit still running.
  - The inviter's month is lost if they deleted their account; the new creator still gets theirs.
- **During a credit:** `GET subscription` answers Pro with `period` null, and `renews_on` is the day the credit ends, when the creator is back on Free.
  - A paid plan in force takes precedence, and the credit resumes when the paid plan lapses.
  - A purchase never shortens a credit.
- **Counts:** `joined_count` counts the creators who joined with the code and verified their email. Each earned the inviter one month, so `months_earned` is the same number in v1.
- **No cap in v1** on the months a creator can earn. Email verification is the only gate.
- **v1 deviation:** the app's sign-up screen (A6) has no code field, so the app sends none. Creators share the code by hand until an invite link exists (Play install referrer, Phase 3).

**Not in v1:** `POST billing/rtdn`, Google Play's real-time notifications. It comes with real Play verification in Phase 3:
- The Pub/Sub OIDC token is verified, and every message is refused while its audience is unset.
- The server asks Google Play about the purchase again instead of trusting the message.

### 4.4 Activity, settings, feedback, devices (A)

| Method and path | Body or result | Example |
|---|---|---|
| `GET activity` | → list of `{id, kind, occurred_at, post_id, post_title, platform, platform_count}`, newest first | `activity_list` |
| `GET settings/notifications`, `PUT settings/notifications` | `{published, failed, reconnect_reminders, assisted, weekly_plan}` → `200` the preferences | `settings_notifications` |
| `POST feedback` | `{kind, message, device_details}` → `204` | — |
| `POST devices` | `{fcm_token}` → `204`, see Push | — |
| `GET health` | no auth → `200 {status: "ok"}`, or `503 {status: "unavailable"}` when the database is unreachable. The `api` container's health check (`compose.prod.yaml`) and `tool/smoke_prod.sh` call it; the app does not (its connectivity comes from the device, `DeviceConnectivityRepository`). | — |
| `GET health/publishing` | no auth → `200 {late: 0}`, or `503 {late: n}` while posts are late (spec R4); for an outside uptime monitor (`docs/BACKEND.md` §8) | — |

**Activity**
- The list holds the last 30 days, counted back from now. A daily task deletes older items.
- `post_id`, `post_title`, `platform` and `platform_count` are null when an item has none.
  - For example, `reconnectNeeded` has a platform and no post.

**Notification preferences**
- **Defaults:** without a saved choice, `published`, `failed`, `reconnect_reminders` and `assisted` are on, and `weekly_plan` is off.
- **`PUT`** sends all five booleans; a missing one is `validation`.
- **Which push each one allows** (slice A6):

  | Preference | Pushes |
  |---|---|
  | `published` | `published` |
  | `failed` | `failed` |
  | `reconnect_reminders` | `reconnectNeeded` |
  | `assisted` | `assistedReminder` and `assistedConfirmed` |
  | `weekly_plan` | the weekly plan push, which has no activity kind |

- The activity screen lists every item, whatever the preferences.

**Feedback**
- **`kind`:** `problem`, `idea` or `other`. Any other is `validation`, field `kind`, code `unknown`.
- **`message`:** spaces around it are removed. Empty is `validation`, field `message`, code `required`. More than 5,000 characters is `too_long`.
- **`device_details`:** null when the creator turns the switch off. Otherwise a line of at most 500 characters (more is `too_long`), such as `pushIt 0.1.0 · android AE3A.240806.036` (app version, system build).
- **Limits:** 10 messages an hour per creator; more is `429 throttled`.
- The team reads feedback in the admin; nobody can edit it there.

**Push** (slice A6)
- **`POST devices {fcm_token}` → `204`.** Registers this device for the signed-in creator, and is sent again when the token changes.
  - A token belongs to the device. If another creator registered it, it moves to this one, with no error, so the previous creator's pushes stop reaching this phone.
- **Signing out:** `POST auth/sign-out` also takes this device's `fcm_token` and removes the device, so a signed-out phone gets no pushes.
- **Messages are data-only, high priority.** The app writes the text from its own l10n and shows it with `flutter_local_notifications`, as it does G1. A message carries the activity item it announces:
  - `kind`, `post_id`, `post_title`, `platform`, `platform_count`
  - FCM data values are strings; a null field is left out.
  - Nothing names the creator.
- **The server sends a push** for an activity item when the creator's preference for its kind allows it (table above), to each of their devices.
- **The app,** on any push, refreshes its data (`RefreshBus`, `pushed`). A tap opens:

  | Kind | Opens |
  |---|---|
  | `published`, `failed`, `assistedConfirmed` | the post, `/library/<post_id>` |
  | `reconnectNeeded` | Accounts, `/accounts` |
  | `assistedReminder` | G2, `/assisted/<post_id>/<platform>` |

- **Delivery:** `PUSH_SENDER` picks the sender. `FcmSender` sends with Firebase Cloud Messaging (HTTP v1), signed in with the service account in `FCM_CREDENTIALS_FILE`; `LogSender`, the default, writes each push to the log.
  - Each device gets its own task, so a retry never repeats another device's push.
  - FCM busy or unreachable (429, 5xx, no connection): tried again with backoff.
  - A token FCM no longer knows (`UNREGISTERED`): its device is removed.
  - Any other refusal (a bad payload, wrong credentials) fails the task and is logged; the device stays.
- **Not in v1:** the weekly plan push. The switch is stored, but nothing sends it.

### 4.5 Media (B, `MediaRepository`)

**In every section of B (§4.5–§4.7):**
- An id that does not exist, or belongs to another user, is `not_found`.
- A missing field, a wrong type or an unknown enum value is `validation`.
- The tables list only the other errors.
- "Example" is the file in `docs/api/examples/` (without `.json`).

| Method and path | Body | Result | Errors | Example |
|---|---|---|---|---|
| `POST uploads` | `{file_name, size_bytes}` | `201` upload: `{id, part_size_bytes, part_count}` | `validation`: empty name; size 0 or less, or over 300,000,000 (`cases/video_limits.json`): field `size_bytes`, code `out_of_range` | `uploads_create` |
| `POST uploads/{id}/parts` | `{numbers: [1, 2]}` | `200` `{parts: [{number, url, expires_at}]}` | `validation`: no number, or a number outside 1 to `part_count`: field `numbers`, code `out_of_range` | `uploads_parts` |
| `GET uploads/{id}` | — | `200` `{id, part_size_bytes, part_count, stored_parts: [{number, size_bytes}]}` | — | `uploads_get` |
| `POST uploads/{id}/complete` | — | `201` `VideoAsset`: `{id, file_name, duration_ms, size_bytes, width, height, frames: [{at_ms, url}]}` | `validation`: a part is missing or the stored size differs from `size_bytes` (field `parts`, code `mismatch`); the file is not a readable video (field `file`, code `not_a_video`) | `uploads_complete` |
| `DELETE uploads/{id}` | — | `204` | — | — |

- **Parts** are numbered from 1. Each is `part_size_bytes` long, except the last one.
- **The phone** `PUT`s each part to its `url`, without the bearer token. The server reads the stored parts from storage, so the phone does not report them. An expired `url` is asked for again.
- **`complete` can be repeated:** after a lost answer, it returns the same `VideoAsset`. Two calls at once also return the same one.
- **A `DELETE` during `complete`** wins: `complete` answers `not_found`.
- **After `DELETE`,** or 24 hours without `complete`, the upload is `not_found`.
- **`DELETE` after `complete`** forgets the upload and keeps the video, since a post may already use it.
- **A part's `url`** accepts exactly that part's length, for one hour.
- **After an unreadable file,** `complete` gives `validation` each time. The app starts a new upload; the server deletes the file after 24 hours.
- **`frames`** are the cover choices of D6 (`cases/cover_frames.json`), cut by `complete`: JPEGs, 360 pixels on the short side, upright, in time order. The app shows them as the video's thumbnails and in the cover picker.
  - A frame that could not be cut or stored is left out, so a video may have fewer frames, or none: the app then draws its grey block.
  - Each `url` is a signed link that lasts 7 days, without the bearer token. Every answer that carries the video signs them again.

### 4.6 Posts (B, `PostsRepository`)

**Post.** The API never sends the post's status. The app derives it (`derivePostStatus` with `cases/post_status.json`). `title` is what the creator typed, at most 100 characters, `""` without one: it names the post and is YouTube's title, and no other platform gets it. The name lists show is the title, else the caption's first line (`Post.title` in the app, `title_of` on the server).

```
{id, video: VideoAsset, title, caption, copies: [{platform, title?, text}], cover_at_ms,
 tiktok: {privacy?, allow_comments, allow_duet, allow_stitch, is_commercial, your_brand, branded_content} | null,
 targets: [{platform, account_id?, scheduled_at?, status, url?, failure_reason?,
            stats: {views, likes, comments, refreshed_at} | null}],
 is_draft, created_at, updated_at}
```

Every key is always present. `?` means the value can be `null`. `tiktok` is `null` when TikTok is not a target. Targets are in `PlatformId` order. `stats.views` is 0 for a platform that counts none (Bluesky): the app shows no views for it (`givesViews`). A copy's `title` is always `null`: titles are the post's (until 0.3.6, YouTube's copy held it; migration `posts.0003` moved them).

**Draft,** as sent by the app:

```
{video_id?, title, caption, platforms: [..], copies: [{platform, title?, text}], cover_at_ms,
 tiktok: {privacy?, allow_comments, allow_duet, allow_stitch, is_commercial, your_brand, branded_content},
 schedule: Schedule | null}
```

`your_brand` and `branded_content` are what commercial content promotes (D7). They count only while `is_commercial` is true, and may be left out, as apps before 0.4.0 do (both `false`). Branded content that is `onlyMe` → `validation`, field `tiktok`, code `branded_content_private`: TikTok refuses it.

`title` may be left out, as the 0.3.5 app does: the title in YouTube's copy then becomes the post's. Copies are stored without titles.

**Schedule:** `{"same_time": time}` or `{"per_platform": {platform: time}}`.

| Method and path | Body | Result | Errors | Example |
|---|---|---|---|---|
| `GET posts` | `?updated_since=` | `200` `{ids, posts, as_of}` | — | `posts_list` |
| `GET posts/{id}` | — | `200` post | — | `posts_get` |
| `POST drafts` | draft | `201` post | `validation`: no video | `drafts_save` |
| `PUT drafts/{id}` | draft | `200` post | `validation`: no video, or not a draft | `drafts_save` |
| `DELETE drafts/{id}` | — | `204` | `validation`: not a draft | — |
| `POST posts` | `{draft, draft_id?}`, header `Idempotency-Key` | `201` post | See "Scheduling" | `posts_schedule` |
| `PUT posts/{id}/schedule` | Schedule | `200` post | `validation`: publishing has started, or the schedule check fails | `posts_reschedule` |
| `POST posts/{id}/cancel` | — | `204` | `validation`: publishing has started | — |
| `POST posts/{id}/edit` | `{title?, caption?}` | `200` `[{platform, outcome}]` (a new title is the post's whatever its platforms; only those that edit titles are asked) | `validation`: neither is given | `posts_edit` |
| `POST posts/{id}/deletion` | — | `202` `[{platform, method, outcome}]` | `validation`: a draft | `posts_deletion` |
| `GET posts/{id}/deletion` | — | `200` `[{platform, method, outcome}]` | `not_found`: no deletion was started | `posts_deletion` |
| `POST posts/{id}/targets/{platform}/retry` | — | `200` post | `validation`: the target has not failed, or its account has expired | `posts_retry` |
| `POST posts/{id}/targets/{platform}/confirm` | — | `204` | `validation`: see "Confirm" | — |
| `POST posts/{id}/targets/{platform}/snooze` | `{delay_ms}` | `204` | `validation`: `delay_ms` is 0 or less, or the target is neither `awaitingUser` nor `scheduled` | — |

A platform the post is not on is `not_found`.

**The answers are intended.** `retry` answers the post and `confirm` and `snooze` answer `204`, as their `PostsRepository` methods return: `retry` returns the post, and `confirmAssisted` and `snoozeAssisted` return nothing, so the app fetches its posts again. Changing them would change the contract, so it waits for a new API version.

**Polling (`GET posts`)**
- `ids` lists **every** post and draft of the user, newest first.
- `posts` holds the full posts: all of them, or with `updated_since` only those changed since then.
- The app drops any post missing from `ids`. This is how it learns that a post was cancelled or deleted, and the server keeps no record of deleted posts.
- `as_of` is the server's time. The app sends it back as the next `updated_since`, so the phone's clock does not matter. The server looks 10 seconds further back, so a change saved during the previous request is not missed; receiving a post twice is harmless.

**Scheduling (`POST posts`)** checks, in this order:
1. no video or no schedule → `validation`
2. the month's video limit → `limit_reached`
3. the platform check (D8, `cases/platform_check.json`) → `validation`, field `platforms`, one code per issue. `captionTooLong` is a platform's text (its own copy, or the shared caption) over its limit (`cases/caption_limits.json`), counted in Unicode code points.
4. the schedule check (`cases/schedule_check.json`) → `validation`

Then:
- It creates a new post id and deletes the draft `draft_id`. A `draft_id` that is not one of the user's drafts is ignored.
- `Idempotency-Key` is required, at most 255 characters (`validation`, field `Idempotency-Key`, code `required` or `max_length`). For 24 hours, the same key returns the first result, without creating or counting a second post. A refused request is not remembered.

**Reschedule and cancel** are refused once any target has left `scheduled` (`cases/reschedule_check.json`). Cancel deletes the post and gives one video of the month back.

**Retry** requeues the target: `scheduled`, at the current time. The next tick publishes it, unless it is found already published.

**Edit**
- A platform not yet published takes the whole edit: `applied`.
- A published one follows `cases/capabilities.json`: `applied` if it allows a field that was sent, otherwise `notSupported`. If the platform refuses the change, the outcome is `failed`.
- Removed platforms are not listed.

**Deletion**
- There is one step per platform the post is still on. `method` comes from `cases/capabilities.json`, except for a post the creator published themselves (confirmed): pushIt has no id to delete it with, so its step is `assisted`.
- Automatic steps start `pending`, then become `removed` or `failed`. Assisted steps become `awaitingUser`.
- An automatic step becomes `assisted` and `awaitingUser` when only the creator can delete the post: the platform says pushIt may not, or the account that posted it is disconnected or assisted now. A sign-in that has only ended makes the step `failed`: reconnecting, then starting again, deletes it.
- Before anything starts, the app previews this per target (F6, `deleteMethodOf`): nothing posted yet is `automatic`, and so is a post pushIt made with an account that can still delete it. A `published` target with no `url` is the creator's own, so it is `assisted`.
- A target with nothing posted is `removed` at once, whatever its method: still `scheduled`, `awaitingUser` (the creator has not posted it), or `failed` with no post.
- A target still `uploading` stays `pending` until the upload settles, then is deleted.
- `POST` again starts the `failed` steps again and leaves the others as they are.
- When every step is `removed`, the post and its stored video are deleted. `GET posts/{id}/deletion` keeps answering for 24 hours, so the last poll sees every step `removed`.

**Confirm**
- While a deletion has a step `pending` or `awaitingUser`, it confirms the deletion: that platform's step must be `awaitingUser`, and becomes `removed`.
- Otherwise it confirms the post: the target must be `awaitingUser` or `scheduled`. It becomes `published`, and an `assistedConfirmed` activity item is recorded.

**Snooze** puts the target back to `scheduled`, `delay_ms` from now.

**Videos**
- A `video_id` that does not exist, or belongs to another user, is `not_found`.
- Several drafts and posts can use one video. A video that none of them uses is deleted 7 days after its upload.

**Accounts:** a target takes the account connected to its platform when the draft is saved or the post is scheduled. Disconnecting it makes `account_id` `null`, and the post counts as changed.

### 4.7 Caption suggestions (B, `CaptionSuggestionsRepository`)

| Method and path | Body | Result | Errors | Example |
|---|---|---|---|---|
| `POST captions/suggestions` | `{caption, platforms: [..]}` | `200` `[{platform, text}]`, one per platform in `PlatformId` order; empty without platforms | `limit_reached`: the plan has no caption variants | `captions_suggestions` |

Where the server has a language model set up, it writes the variants; otherwise, or for any variant it can't give, they come from templates (`docs/BACKEND.md` §5). The shape is the same.

`ConnectivityRepository` has no endpoint: it stays on the device.

## 5. Shared contract files (`docs/api/`)

| Folder | Content | Read by |
|---|---|---|
| `examples/<endpoint>.json` | One real response per endpoint | Backend serializer tests (exact output) and Dart decoder tests |
| `cases/<rule>.json` | Inputs and expected results for every rule both sides implement: plan limits, platform check, schedule check, post status, capabilities, video limits, caption limits, cover frames | pytest and `flutter test` |

A rule or JSON shape that drifts on one side fails that side's tests. Each file belongs to the owner of its domain.

## 6. v1 defaults

These are open product decisions; the humans can change any of them before Phase 1.

| Topic | Default |
|---|---|
| Accounts per platform | One. Studio's "several brands" comes later. |
| Maximum video size | 300,000,000 bytes, the strictest platform (Bluesky). Today the app checks 300 MiB; Agent B aligns `maxVideoSizeBytes`. |
| "This month" | The user's time zone |
| X | Sandbox adapter only; no real adapter until the humans accept the per-post price (spec F15, R5) |
| Caption suggestions | Templates; a language model later (F16) |
| Referral months | No cap on the Pro months a creator earns by referral (decided 2026-12-03) |
