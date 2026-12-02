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

The app maps it to `AppFailure`. `AppFailure` has no payload, so `message` and `fields` are for logs only.

| Response | `AppFailure` |
|---|---|
| No response: no connection, timeout, DNS or TLS failure | `NetworkFailure` |
| `404`, code `not_found` | `NotFoundFailure` |
| `403`, code `limit_reached`: account limit, videos this month, or a plan feature (X, caption variants) | `LimitReachedFailure` |
| `400`, code `validation` | `ValidationFailure` |
| `401` | Refresh the access token once and repeat the request. If the refresh fails, clear the tokens; `watchUser` emits `null`. |
| `429`, code `throttled`: `auth/verification/resend` again within 60 s | `UnknownFailure`; the app's own 60 s cooldown keeps it from happening |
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
| `POST auth/register` | `{name, email, password, time_zone}` → `201` tokens + user | Validation: empty name, invalid email, password under 8 characters, unknown IANA time zone, email taken (in any case). Sends the verification email. |
| `POST auth/token` | `{email, password}` → tokens + user | A wrong pair → `validation` |
| `POST auth/token/refresh` | `{refresh}` → `{access, refresh}` | Rotates: the used refresh token then answers `401`. Access tokens last 15 minutes, refresh tokens 30 days. |
| `POST auth/google` | `{id_token, time_zone}` → `200` tokens + user | The ID token must be for one of the server's `GOOGLE_CLIENT_IDS`, with an email Google verified. A new email creates a verified account with no password, in `time_zone`. An existing account that never verified its email loses its password and is signed out everywhere. Otherwise → `validation`. |
| `POST auth/sign-out` | `{refresh}` → `204` | No access token needed: the refresh token is the credential (refreshing first would rotate it). Blacklists it; an invalid one is ignored. |
| `POST auth/verification/resend` | — → `204` | Sends nothing once verified. Again within 60 s → `429 throttled`; the app waits 60 s too. |
| `POST auth/password-reset` | `{email}` → `204` | Always `204`, whether or not the email exists. At most one email per address per minute. |
| `GET me` | → user `{id, name, email, is_email_verified}` | |
| `PATCH me` | `{time_zone}` → user | An unknown IANA time zone → `validation` |
| `DELETE me` | — | Deletes the account, its videos, posts and tokens (spec F1, R12) |
| Web pages | `GET /verify-email/<uid>/<token>/`; `GET` and `POST {password}` `/reset-password/<uid>/<token>/` | Server-rendered pages opened from the emails, outside `/api/v1/`. Each link works once; a new password signs the user out everywhere. |

### 4.2 Connected accounts (A, `AccountsRepository`)

| Method and path | Body or result | Notes |
|---|---|---|
| `GET accounts` | → list of `{id, platform, handle, label, account_type, mode, health, sign_in_expires_at}` | |
| `POST accounts/connect` | `{platform, mode}` → `{authorization_url}` (automatic) or the account (assisted) | `limit_reached` at the plan's account limit (expired accounts count), or for X on Free. In v1, an already connected platform is reconnected. |
| `GET oauth/<platform>/callback` | Web | Stores the tokens, then redirects to the app's deep link |
| `POST accounts/{id}/reconnect` | → `{authorization_url}` | |
| `DELETE accounts/{id}` | — | Revokes the platform token |

`health` is computed by the server: `expired` once `sign_in_expires_at` has passed, `expiringSoon` within 7 days of it, else `connected` (no expiry counts as connected). An `expired` account fails its automatic targets with `signInExpired`.

### 4.3 Plans, subscription, usage, referral (A, `SubscriptionRepository`, `ReferralRepository`)

| Method and path | Body or result |
|---|---|
| `GET plans` | → list of `{tier, monthly_price_usd, yearly_price_usd, account_limit, monthly_post_limit (null = unlimited), has_statistics, has_x, has_caption_variants}` |
| `GET subscription` | → `{plan, period, renews_on}`, where `period` and `renews_on` are null on Free |
| `GET usage` | → `{posts_this_month, connected_accounts, resets_on}` |
| `POST billing/purchases` | `{product_id, purchase_token}` → subscription. Verified with Google Play; sandbox mode accepts a test token. |
| `POST billing/rtdn` | Google Play real-time developer notifications (Pub/Sub push) |
| `GET referral` | → `{code, joined_count, months_earned}` |

### 4.4 Activity, settings, feedback, devices (A)

| Method and path | Body or result |
|---|---|
| `GET activity` | → list of `{id, kind, occurred_at, post_id, post_title, platform, platform_count}`, newest first, last 30 days |
| `GET settings/notifications`, `PUT settings/notifications` | `{published, failed, reconnect_reminders, assisted, weekly_plan}` |
| `POST feedback` | `{kind, message, device_details}`. An empty message → `validation`. |
| `POST devices` | `{fcm_token}` registers this device for push |

### 4.5 Media (B, `MediaRepository`)

| Method and path | Body or result |
|---|---|
| `POST uploads` | `{file_name, size_bytes}` → `{id, part_size_bytes, part_count}`. A size over the limit → `validation`. |
| `POST uploads/{id}/parts` | `{numbers: [..]}` → signed `PUT` URLs |
| `GET uploads/{id}` | → the parts already stored, to resume |
| `POST uploads/{id}/complete` | → `VideoAsset {id, file_name, duration_ms, size_bytes, width, height}` |
| `DELETE uploads/{id}` | Aborts the upload |

### 4.6 Posts (B, `PostsRepository`)

| Method and path | Body or result |
|---|---|
| `GET posts` | → every post and draft, newest first. Accepts `?updated_since=`. |
| `GET posts/{id}` | → post, or `not_found` |
| `POST drafts`, `PUT drafts/{id}`, `DELETE drafts/{id}` | Draft without a video → `validation`; deleting a non-draft → `validation` |
| `POST posts` | `{draft, draft_id?}` → the new post. Uses `Idempotency-Key`. |
| `PUT posts/{id}/schedule` | `{same_time}` or `{per_platform: {platform: time}}` → post |
| `POST posts/{id}/cancel` | Gives one video of the month back |
| `POST posts/{id}/edit` | `{title?, caption?}` → list of `{platform, outcome}` |
| `POST posts/{id}/deletion`, `GET posts/{id}/deletion` | Starts or restarts the job; then → list of `{platform, method, outcome}` |
| `POST posts/{id}/targets/{platform}/retry` | → post. The target is requeued. |
| `POST posts/{id}/targets/{platform}/confirm` | The creator posted it or, during a deletion, deleted it |
| `POST posts/{id}/targets/{platform}/snooze` | `{delay_ms}` |

**Rules the server keeps from the fakes:**
- **`POST posts` checks, in this order:**
  1. no video or no time → `validation`
  2. the month's video limit → `limit_reached`
  3. the platform check (D8) → `validation`
  4. the schedule check → `validation`

  Scheduling creates a new post id and deletes the draft.
- **Reschedule and cancel** are refused (`validation`) once any target has left `scheduled`.
- **Retry** is refused (`validation`) unless the target failed and its account has not expired.
- **Edit:** a platform not yet published takes the whole edit. A published one follows the capability table, otherwise its outcome is `notSupported`.
- **Delete:** Instagram and TikTok wait for the creator (`awaitingUser`). The others are deleted by the API.
- **Confirm** is a deletion step while a deletion is running. Otherwise the target becomes `published`, and an `assistedConfirmed` activity item is recorded.

### 4.7 Caption suggestions (B, `CaptionSuggestionsRepository`)

| Method and path | Body or result |
|---|---|
| `POST captions/suggestions` | `{caption, platforms}` → list of `{platform, text}`, one per platform in `PlatformId` order. A plan without caption variants → `limit_reached`. |

`ConnectivityRepository` has no endpoint: it stays on the device.

## 5. Shared contract files (`docs/api/`)

| Folder | Content | Read by |
|---|---|---|
| `examples/<endpoint>.json` | One real response per endpoint | Backend serializer tests (exact output) and Dart decoder tests |
| `cases/<rule>.json` | Inputs and expected results for every rule both sides implement: plan limits, platform check, schedule check, post status, capabilities, video limits | pytest and `flutter test` |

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
