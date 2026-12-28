# Backend — pushIt API

The backend replaces the fake data layer.
- A Django REST API in `backend/`.
- Its Flutter clients in `lib/data/remote/`, behind the same repository interfaces.
- Cubits and widgets do not change.
- The fakes, scenarios and Developer menu stay: tests and `DATA_SOURCE=fake` still use them.

Ownership and phases are in `docs/PLAN.md` §Backend phase. The wire contract is in `docs/API.md`.

## 1. Choices fixed by the spec (§5.4)

| Area | Choice |
|---|---|
| API | Django and Django REST Framework. The admin site is used to inspect posts, failed jobs and accounts. |
| Database | PostgreSQL. There is one row per video per platform (`PostTarget`), with its own state and the platform's post id. This row is the source of truth for publishing, editing and deleting. |
| Jobs | Celery workers and Celery Beat, on Redis. The schedule lives in the database, not in delayed queue jobs. |
| Video storage | Any S3-compatible storage: Cloudflare R2 is planned for production, and the demo server uses DigitalOcean Spaces (§8); moto's S3 server (service `s3`) stands in for it locally and in CI, since MinIO no longer publishes public images. The phone uploads straight to storage through short-lived signed links, never through the API. A video is deleted 7 days after its last platform publishes it. |
| Platform tokens | Encrypted in the database, exchanged on the server and never sent to the phone. Disconnecting revokes the token. |
| Push | Firebase Cloud Messaging. |
| Payments | Google Play Billing. The server verifies each purchase with the Google Play Developer API and receives renewals and cancellations as real-time developer notifications. |
| Plan rules | Enforced by the server. The app's own rules (`lib/domain/rules`) give instant feedback; the server's answer wins. |
| Hosting | One server running Docker Compose, with automatic HTTPS (Caddy). |

## 2. Stack and tooling

- **Python 3.13 and `uv`.** `uv` pins the interpreter (`.python-version`) and the dependencies (`uv.lock`) on both machines.
- **Django and DRF.** The version is pinned in Phase 0: the current LTS.
- **API tooling:**
  - `drf-spectacular`: the OpenAPI schema is committed as `backend/openapi.yaml`, and CI fails when it is stale.
  - `djangorestframework-simplejwt`: access and refresh tokens, with refresh rotation and a blacklist.
- **Security and jobs:**
  - `cryptography` (MultiFernet) for the platform tokens; the keys come from `FIELD_ENCRYPTION_KEYS` (comma-separated Fernet keys; the first encrypts, the others still decrypt), so they can be rotated.
  - `celery[redis]` and `django-celery-beat`.
- **Outside services:**
  - `boto3` for the S3 API (R2, Spaces, moto).
  - `firebase-admin` for FCM.
  - `google-auth` and `google-api-python-client` for Google ID tokens and the Play Developer API.
- **Tests:** `pytest`, `pytest-django`, `factory_boy` and `time-machine`.
- **Lint and structure:** `ruff` (format and lint) and `import-linter` (§4).
- **No version, OAuth scope, quota or price is assumed.** Each is checked against the official documentation when the code that needs it is written, and the source goes in a comment.

## 3. Layout

```
backend/
  pyproject.toml  uv.lock  .python-version  manage.py  Dockerfile  .env.example  openapi.yaml
  compose.yaml          db (Postgres), redis, s3 (moto), api, worker, beat
  compose.prod.yaml     production: adds caddy, uses S3-compatible storage (R2 or Spaces) instead of s3
  config/               settings (base, dev, test, prod), urls, celery, wsgi, asgi
  pushit/
    core/        (A) base model (UUID id, created_at, updated_at), error envelope and exception
                     handler, pagination, EncryptedTextField, storage client, permissions
    users/       (A) custom User (email login), JWT, Google sign-in, verify-email and
                     reset-password pages, account deletion
    accounts/    (A) ConnectedAccount, OAuth state and callback, encrypted tokens, health,
                     token refresh and reconnect reminders
    billing/     (A) plan catalogue, Subscription, MonthlyUsage, Play verification, notifications, referral
    activity/    (A) ActivityItem (kept 30 days), notification preferences, Device (FCM),
                     push sender, feedback
    platforms/   (B) PlatformAdapter protocol, capabilities and video limits (server twins),
                     sandbox adapter, registry
    media/       (B) VideoAsset, multipart upload sessions, metadata probe (ffprobe), cover frames (ffmpeg), cleanup
    posts/       (B) Post, PostTarget, PlatformCopy, TikTokSettings, drafts, schedule, edit,
                     deletion job, assisted confirm and snooze
    publishing/  (B) Beat tick, due-target locking, per-target state machine, idempotent
                     retries, statistics refresh
    captions/    (B) caption suggestions: templates now, a language model later (F16)
  tests/                mirrors pushit/
```

## 4. Dependency direction

Apps depend one way only. `import-linter` checks this in CI; it is the backend twin of `test/architecture`.

```
core < users < {platforms, billing, activity, media} < accounts < posts < {publishing, captions}
```

**Rules:**
- **Imports go down only.** An app imports only apps to its left, never one at its own level or to its right.
  - **Reverse relations count too,** though `import-linter` cannot see them: `billing` never reads `user.connected_accounts`. An answer that needs both sides is built in the higher app; `accounts` counts the accounts and serves `GET usage` through `billing.services.usage_of(user, connected_accounts=...)`.
- **Adapters get credentials as arguments.** `platforms` imports only `core`. `accounts.services.credentials_for(account)` returns fresh tokens, so an adapter never reads the database.
- **The video count is billing's own counter.** `billing` keeps a `MonthlyUsage` counter; it never counts posts.
  - `posts` calls `billing.services.consume_post(user)` inside the schedule transaction, which raises `LimitReached`.
  - It calls `release_post(user)` inside the cancel transaction.
  - Both lock the counter row (`select_for_update`), so two requests cannot pass the limit together.
- **Deleting a user cascades.** Each app cleans its own side effects in a delete receiver on its own model: `media` deletes the stored objects, `accounts` revokes the tokens. `users` imports neither.
- **Foreign keys across owners point only to A's models.** These are `users.User` and `accounts.ConnectedAccount`, which A creates in Phase 0. A field that B needs on them is requested in a `for-agent-a` issue.

**Inside an app:**

| Module | Holds |
|---|---|
| `models.py` | Fields, constraints, `TextChoices`. No business rules. |
| `services.py` | Every write and every rule, as plain functions taking the user first. Raise `core.errors` exceptions. Also the reads, in an app with no `selectors.py`. |
| `selectors.py` | Reads, as plain functions returning querysets or values, once an app has enough of them for a module (`posts`) |
| `serializers.py` | Shape and type validation only |
| `views.py` | Thin: authenticate, parse with a serializer, call one service or selector, serialize |
| `tasks.py` | Celery tasks; each one calls a service |
| `admin.py` | Admin registration |

## 5. Key mechanisms

**Publishing (spec F6, R4)**
- **Modules:** `pipeline.py` moves due targets to their platforms; `services.py` holds the creator's retry, confirm and snooze; `stats.py`, `lateness.py`, `editing.py` and `deletion.py` hold the rest. `locks.py` takes the locks, `notices.py` records activity items.
- Beat runs `publishing.tick` every minute:
  1. It asks the platform about each `processing` target first, so a platform gets at least a minute.
  2. It takes up again any upload whose worker has said nothing for 30 minutes.
  3. It moves the due targets on. It locks their posts with `skip_locked`, so two ticks never take the same post.
- A target moves through `scheduled`, `uploading`, `processing`, then `published` or `failed`. Each move touches its post (`Post.touch`), so `GET posts?updated_since` sees it.
- **Locks:** every change locks the post, then its targets, then a deletion job, as rescheduling and cancelling do, so they never wait on each other in a circle (`publishing/locks.py`). Nothing is locked while a platform is called.
- **A post is never published twice.** Each publish call counts as an attempt (`attempts`). From the second on, the worker first asks the adapter whether the post already exists (`exists`, by the target's id as reference). A network error is tried 3 times, a minute more apart each time. So is a refused sign-in that renews, a minute later. Any other refusal fails at once.
- **An upload is never stuck.** One taken up again after its 3 attempts only asks the platform: a post found goes on to `processing`; otherwise the target fails with `unknown`.
- A `processing` target whose platform answers "still processing" is left as it is, so the app doesn't fetch the post again every minute.
- A missing account, or a sign-in that has ended and won't renew, fails the target with `signInExpired`. A `processing` target is asked about once more as soon as its sign-in is renewed.
- **Activity and pushes:**
  - Each failed target records a `failed` item with its platform.
  - A `published` item is recorded once nothing due is still on its way. Its `platform_count` counts the platforms published since the post's last `published` item, so a post with a time per platform gets one item per time.
  - Each item's push is sent after the commit.
- **Retry** requeues a failed target, `scheduled` now; the tick publishes it, nothing inline.
  - Its earlier calls count as one attempt, so its first call asks `exists` before publishing, then it has 2 more.
  - A target left without an account (disconnected) takes the platform's current account. With none, or an expired one, retry is refused.
- **Assisted targets:**
  - At their time, they become `awaitingUser`, an `assistedReminder` activity item is recorded, and a push is sent.
  - The app's G1 listener reacts to the target's change in `watchPosts`.
  - **Confirm:** the creator posted it, so it becomes `published`, with no link, and an `assistedConfirmed` item and push. A later `published` item doesn't count it again.
  - **Snooze:** it goes back to `scheduled`, `delay_ms` from now, and reminds again then.
- Retry, confirm and snooze lock the post, then the target. A draft, or a platform the post is not on, is `not_found`.
- **Statistics (spec F12):** every hour, beat runs `publishing.refresh_all_stats`.
  - **First numbers:** a minute after a platform publishes a target (`stats.FIRST_AFTER`). The task that saw it go live queues `refresh_stats` itself, so a creator doesn't wait for the next hourly run.
  - A target a platform published gets its numbers every 4 hours in its first week, then daily. A run takes up to 500, never-asked first, then oldest.
  - Each refresh asks `status` first. A post the platform no longer has (deleted there directly) becomes `removed` (spec F8).
  - A platform that can't answer is asked again next hour.
  - Left out, as they would always come first: confirmed targets (no numbers to fetch), and targets without an account or whose sign-in has ended.
  - Unchanged numbers don't mark the post changed, so the app doesn't fetch it again.

**Upload (spec F3)**
- The phone uploads with S3 multipart:
  1. create a session
  2. ask for signed part URLs
  3. `PUT` each part, reporting progress
  4. complete
- Pause stops after the current part. Resume asks the server which parts are done. Cancel aborts the session.
- **Completion:** the server checks the size against the limit and probes the duration and dimensions with `ffprobe` over a signed GET. It then creates the `VideoAsset` in a short locked transaction; joining and probing, which may take a minute, run with none open.
- **Frames (`media/frames.py`):** between probing and saving, still with no transaction open, `ffmpeg` cuts the cover choices of D6 (`cases/cover_frames.json`) over the same signed GET, one at a time, with one 12-second budget for all of them: `complete` is a request, and the app gives up after 30 seconds. They are stored as `frames/<upload id>/<ms>.jpg`, and the `VideoAsset` lists the times stored. A frame that fails is skipped. Deleting the video deletes every frame it may have; a cancel that wins during cutting deletes the frames just stored.
- **Cleanup:** sessions left unfinished for 24 hours are aborted. Videos are deleted 7 days after their last publish.

**Edit everywhere (spec F11, `publishing/editing.py`)**
- The post is saved first, as the app's fake does: the shared caption, and the YouTube copy's title and text. A post not on YouTube keeps no title, and other copies keep their own text. Platforms not yet published take the edit when they publish: `applied`.
- Then each platform that has the post (`published`, or still `processing`) is asked, with no lock held, for only the fields it can edit (`capabilities`):
  - none of the sent fields → `notSupported`
  - the platform refuses, or the account's sign-in has ended → `failed`
- **Known gap:** a target `uploading` while the edit is saved may publish the old text. It reports `applied`.

**Delete everywhere (spec F8, `publishing/deletion.py`)**
- A persisted `DeletionJob` (one per post, by the post's id, not a foreign key) holds one `DeletionStep` per platform: method `automatic` or `assisted`, outcome `pending`, `removed`, `awaitingUser` or `failed`. The rules are in `docs/API.md` §4.6, Deletion.
- **Automatic steps** run in Celery (`delete_on_platform`):
  - A target still `uploading` is looked at again every minute until it settles.
  - A target with no post on the platform, or one already `removed` there, needs no call.
  - Network errors, and a refused sign-in that renews, are tried 3 times; any other refusal, or an ended sign-in, fails the step.
  - A post whose account is disconnected or assisted now waits for the creator: no sign-in will come back to it.
- **Assisted steps** wait for the creator's confirm, which during a deletion confirms the step, not the post.
- Starting the job again restarts the failed steps (F7's Retry) and leaves the others.
- **Finishing:** when every step is `removed`, the post goes, with its stored video unless another post or draft uses it. Nothing is given back to the month.
- The job answers `GET` for 24 hours after; a daily beat task, `forget_finished_deletions`, removes older ones.
- **Locks:** the post, then its targets, then the job, as publishing takes them. Nothing is locked while a platform is called.

**Caption suggestions (spec F16, `captions/`)**
- `POST captions/suggestions` gives one variant per asked platform, in Platform order.
- Pro and Studio only (`has_caption_variants`); other plans get `limit_reached`.
- **Written by a language model** where one is set up (`captions/writer.py`): any service that speaks OpenAI's chat completions, such as Groq, OpenRouter, Gemini, Mistral or Ollama. `CAPTIONS_AI_URL` and `CAPTIONS_AI_MODEL` go together; `CAPTIONS_AI_KEY` stays empty for a service that needs none (§6).
  - One request asks for every platform, each with its text limit and style, in the caption's language. The caption is sent between quotes, and the model is told not to follow instructions inside it.
  - The answer must be a JSON object, read even inside prose or a code block. A variant that is missing, blank or over its platform's limit is replaced by its template.
  - The service down, slow (20 seconds, under the app's 30), refusing the key, or answering something else: every variant is its template, and a warning is logged without the key. The button always works.
  - `CAPTIONS_AI_DAILY` suggestions per creator and day (30 unless set), counted in the cache; the templates answer after. An empty caption or no platform asks nothing.
- **Otherwise, templates** (`captions/templates.py`), the twins of the app's `fixtureCaptionVariant`, so fake and API show the same variants. The contract is the same either way.

**Accounts**
- **Connecting.** An automatic account is connected by OAuth (`docs/API.md` §4.2):
  1. the API returns the platform's authorization URL
  2. the app opens it in the browser
  3. the platform calls the API's callback, which redirects to the app's deep link with a one-time result
  4. the signed-in app sends the result to the API, which exchanges the code and stores the tokens
- An assisted account is created without sign-in (C3).
- **Health.** `health` and `sign_in_expires_at` are computed by the server, which owns the `expiringSoon` threshold.
- **Renewal** (`accounts/renewal.py`, hourly beat task `keep_sign_ins_fresh`):
  - The server renews a sign-in 8 days before it ends, ahead of the 7-day `expiringSoon`, so a sign-in that renews never shows as expiring.
  - It renews under the account's row lock, and so does `fresh_credentials_for`, which publishing calls. A platform that rotates refresh tokens accepts each one once.
  - Where the access token ends before the sign-in and the adapter calls with the stored one (Bluesky's 2 hours), the account keeps its end (`access_expires_at`), and `fresh_credentials_for` renews it 15 minutes ahead. The hourly task leaves those to the calls.
  - When a platform sends no new refresh token, the old one is kept.
  - An outage (`network`, `unknown`) waits for the next run. Any other refusal ends the sign-in at once.
- **A refused call** (`check_refused_sign_in`): when a publish, status, numbers, edit or delete call answers `signInExpired`, the server doesn't wait for the known end, which some platforms never give.
  - With a refresh token, it renews the sign-in at once. If that works, only the access token had ended, and the call is made again. If the platform refuses, the sign-in ends: the account is `expired`, and the reminder follows.
  - Without one (Instagram), the sign-in ends at once.
  - Credentials replaced since the call began (a renewal, a reconnection) are left alone.
- **Reminders:** a sign-in that ends within 7 days, or has ended, gets one `reconnectNeeded` activity item with a push. A new sign-in brings a new expiry and re-arms the reminder.
- **v1 default:** one account per platform. Connecting a platform that is already connected reconnects it.

**Activity** (`activity/`)
- `GET activity` filters the last 30 days itself. The daily beat task `forget_old_activity` deletes older items, so the table stays small.
- Notification preferences default to on, except the weekly plan. Push (slice A6) reads them; the activity list ignores them.
- Feedback is stored for the team: read-only in the admin, 10 messages an hour per creator.
- **Push:**
  - `notify` checks the creator's preference for the kind, then queues `send_push` with one data-only message for each of their devices. Callers run it after the commit.
  - `PUSH_SENDER` names the sender. `LogSender` logs each push, without the token, until Firebase Cloud Messaging is set up (Phase 3).
  - A device token belongs to whoever registered it last. Signing out with it (the `users` signal `signed_out`) removes the device.

**Sandbox platforms**
- Until a platform's real adapter exists, and in tests and local runs, a sandbox adapter stands in for it:
  - a consent page that approves at once
  - deterministic outcomes that reproduce the fakes' behaviour
  - failure injection through the environment
  - its posts in Redis, so the API and the workers see the same ones: `SANDBOX_REDIS_URL`, the cache's database unless set, apart from the broker's queues
  - a token it revoked, or replaced on refresh, refused as `signInExpired`; a token it never issued still works, so tests can make up their own
- Only where `PLATFORMS_SANDBOX` is on: dev and tests turn it on, it is off unless set, and production refuses to start with it.
  - Without it, a platform with no real adapter is unavailable: `connect` and `reconnect` refuse it (`docs/API.md` §4.2) and the consent page answers 404.
  - So production offers no platform until its real adapter ships.
  - Accounts and targets made while it had an adapter (a copied database, a withdrawn adapter) fail as `unknown`, like any platform error: renewal tries again at the next run, a target, deletion step or edit fails, and a revocation is only logged.
- A real adapter replaces the sandbox for its platform everywhere on a server that has its keys (`pushit/platforms/registry.py`). YouTube, Instagram, Bluesky and TikTok have one; the others follow in Phase 3.

**YouTube** (`platforms/youtube.py`, `platforms/google_oauth.py`, `platforms/http.py`)
- Real where `YOUTUBE_CLIENT_ID` and `YOUTUBE_CLIENT_SECRET` are set (§6). Without them it is the sandbox's, as on the demo server. Tests blank both and answer for Google themselves (`tests/platforms/fake_google.py`).
- **Sign-in:** Google's access tokens last an hour, so each adapter call asks for a new one with the refresh token. `sign_in_expires_at` is the end of the refresh token when Google gives one, else `null`; never the access token's hour, which would show every account as expiring and remind the creator every hour.
  - The creator can untick YouTube on Google's page, or have no channel: the connection is refused (`rejected`).
  - Revoking one token ends every token the Google project has for that account. So a reconnect doesn't revoke the old one (`revoking_ends_every_sign_in`); disconnecting, or going assisted, does.
  - A sign-in with no known end that the creator withdraws at Google shows as connected until the next call to YouTube, which ends it (Accounts, a refused call).
- **Upload:** one resumable session, streamed from storage in 8 MiB chunks. `YOUTUBE_PRIVACY` says who sees the video: `private` unless set, as YouTube's own default is public.
- **Never twice:** YouTube lists a video from the moment a session opens, even if nothing arrives, so a second session is a second video. The session's address is therefore kept in the cache for 7 days, by the target's id, before the first byte leaves.
  - `exists` asks that session: one that finished gives its answer again, so a lost answer is found.
  - `publish` goes on with an unfinished one, from the byte YouTube stopped at. If the creator edited the text in between, the video gets it at the end.
  - Only a session YouTube has dropped is replaced by a new one. The old one then leaves an unwatchable video in YouTube Studio: pushIt never learns its id, so the creator deletes it. The same happens when the answer that opens a session is lost.
  - Nothing is added to the creator's video. Each failed attempt is logged with its reason.
- **Text:** the title is cut at 100 characters and the description at 5,000. `<` and `>`, which YouTube refuses, become look-alikes. No title at all becomes "Untitled".
- **Errors:** an outage or a rate limit is `network`; an ended sign-in, `signInExpired`; pushIt's own quota or keys, `unknown`, so no creator's sign-in ends for them; anything else, `rejectedByPlatform`. Error messages carry YouTube's reason, never a token or a link.
- **Not sent:** the cover frame (`cover_at`).
- **Quota** (the Google project's, per day): 100 uploads, and 10,000 units for the rest: a read costs 1, an edit or a delete 50.

**Instagram** (`platforms/instagram.py`, `platforms/meta_graph.py`, `platforms/http.py`)
- Real where `META_APP_ID`, `META_APP_SECRET` and `META_LOGIN_CONFIG_ID` are set (§6). Without them it is the sandbox's, as on the demo server. Tests blank all three and answer for Meta themselves (`tests/platforms/fake_meta.py`).
- **Sign-in:** Meta's Unified login. The login configuration, made in Meta's dashboard, says which permissions it asks for and whether a sign-in ends. There is no refresh token and no PKCE.
  - Refused (`rejected`) without `instagram_basic` or `instagram_content_publish`, or when the creator approves none or several accounts: a post on the wrong one would be public.
  - Only creator and business accounts. A personal one is added without signing in, and pushIt reminds.
  - An account pushIt is no longer let into is `signInExpired`.
- **Publishing:** a container, that nobody sees, takes the video; once Meta has prepared it, it is published as a reel, which is always public.
  - `publish` streams the video from storage into the container and publishes it if Meta is ready. If not, the target is `processing` with `container:<id>` as its remote id, and the minute check (`status`) publishes it, then saves the reel's own id and link.
  - The cover frame is sent (`thumb_offset`).
- **Never twice:** the container is kept in the cache for a day, by the target's id, before the first byte leaves; Meta keeps it as long.
  - A retry goes on with it from the byte Meta stopped at. Publishing one container again gives the same reel, so a lost answer is asked for again.
  - Edited in between, or given up by Meta: a new container. The old one was never published, so nobody sees it.
- **Deletion** needs `instagram_manage_contents`. Without it Meta refuses, and the step is left to the creator (`docs/API.md` §4.6).
  - A post deleted while Meta prepares it is marked in the cache, and never goes live.
- **Text:** the caption is cut at 2,200 characters. Over 30 hashtags or 20 mentions, Meta refuses the post (`rejectedByPlatform`). A published caption can't be edited.
- **Errors:** an outage, Meta's own trouble or too many calls is `network`; an ended sign-in, `signInExpired`; anything else, `rejectedByPlatform`. Error messages carry Meta's codes, never a token or a link.
- **Limits** (per account): 100 posts in 24 hours.

**Bluesky** (`platforms/bluesky.py`, `platforms/http.py`)
- Real where `BLUESKY_ENABLED` is on (§6): it needs no keys of pushIt's. Off, it is the sandbox's, as on the demo server. Tests turn it off and answer for Bluesky themselves (`tests/platforms/fake_bluesky.py`).
- **Sign-in:** an app password, which the creator makes in Bluesky (Settings, Privacy and security, App passwords). Bluesky's own sign-in (OAuth) needs a public `https://` address for pushIt, which a laptop doesn't have.
  - The app opens pushIt's page `/oauth/bluesky/sign-in` instead of a platform's: the creator types their handle and the app password there. The page signs in, then goes on to the callback with a one-time code, like a platform's consent page. The rest of the round trip is unchanged (`docs/API.md` §4.2).
  - pushIt keeps the session Bluesky gives back, never the password: an access token of 2 hours and a refresh token of 90 days. `sign_in_expires_at` is the refresh token's end.
  - The account's own password opens a session that could change the account itself: pushIt ends that session at once and asks for an app password.
  - Bluesky takes each refresh token once, so the adapter never renews by itself. The account keeps when its access token ends (`access_expires_at`), and `fresh_credentials_for` renews it under the account's lock when it ends within 15 minutes; each renewal gives 90 more days. The hourly task renews only sign-ins that end within 8 days, like the others.
  - Revoking ends this session only. The app password goes on until the creator revokes it in Bluesky.
- **Publishing:** the video goes to Bluesky's video service (`video.bsky.app`), with a token of 30 minutes the creator's server gives for it. Once the service has prepared it, the post is made with it. Bluesky shows no video before.
  - `publish` sends the video and makes the post if the video is ready. If not, the target is `processing`, and the minute check (`status`) makes the post.
  - The remote id is the post's `at://` address from the start, and the link `https://bsky.app/profile/<did>/post/<key>`.
  - The video's width and height are sent, so Bluesky lays it out before it plays. Not sent: the cover frame; Bluesky picks its own.
- **Never twice:** the post's record key is chosen before the first byte leaves, and kept in the cache for a day, by the target's id, with the video's job. Bluesky refuses a second post with the same key, and knows a video sent again by its bytes, so a lost answer never makes a second post.
  - A retry after an edit sends the new text, as long as the post isn't made yet.
- **Deletion** is real. A post deleted while its video is prepared is dropped from the cache and never goes up. One the creator deletes on Bluesky stays deleted.
- **Text:** D8 and the server stop one over 300 characters (`caption_limits.json`; Bluesky's limit is 300 graphemes), and the adapter cuts what still is. Hashtags and links are marked (facets), or Bluesky shows them as plain text. Mentions are not.
- **Edits:** none. Seen on 22 December 2026: Bluesky allows edits for five minutes after a post, in beta, which is too soon for pushIt's.
- **Numbers:** likes and replies. Bluesky counts no views: they stay 0 on the wire, and the app shows none.
- **Errors:** an outage or too many calls is `network`; an ended or refused token, `signInExpired`; anything else, `rejectedByPlatform`. An account whose e-mail isn't confirmed may not post videos: `rejectedByPlatform`, with Bluesky's words.
- **Limits:** a video of 300 MB and 10 minutes at most (`docs/api/cases/video_limits.json`), and a number of videos per day that Bluesky doesn't publish.

**TikTok** (`platforms/tiktok.py`, `platforms/http.py`)
- Real where `TIKTOK_CLIENT_KEY`, `TIKTOK_CLIENT_SECRET` and `TIKTOK_REDIRECT_URI` are set (§6). Without them it is the sandbox's, as on the demo server. Tests blank all three and answer for TikTok themselves (`tests/platforms/fake_tiktok.py`).
- **Until TikTok audits pushIt** (`TIKTOK_AUDITED` off): every post is "Only me", the account itself must be private, and at most 5 creators a day may post. The server then offers "Only me" alone, whatever the account allows.
- **Sign-in:** Login Kit, with `user.info.basic` and `video.publish`. TikTok sends creators back only to a registered `https://` address, never to `localhost`.
  - `TIKTOK_REDIRECT_URI` is a small public page (`tool/tiktok_pages/index.html`, on GitHub Pages) that passes TikTok's answer on to this server's `/oauth/tiktok/callback`. It holds no secret: the code is of no use without the app's secret. The rest of the round trip is unchanged (`docs/API.md` §4.2).
  - A web app has no PKCE. Refused (`rejected`) when the creator unticks posting; pushIt then revokes the tokens it got.
  - The access token lasts 2 hours and the refresh token about 180 days; each renewal may change both. Like Bluesky's, the access token is renewed before a call (`access_expires_at`).
  - Revoking ends the creator's approval of pushIt, so every token.
- **Publishing:** a direct post with a file upload. Before each post, pushIt reads what the account may post now (`creator_info`), as TikTok asks:
  - a privacy the account doesn't offer, or a video longer than its own limit, is refused before anything is sent;
  - comments, Duet and Stitch stay off unless the creator allowed them, and stay off where the account turned them off;
  - commercial content is disclosed: the creator's own brand (`brand_organic_toggle`), another's (`brand_content_toggle`), or both.
  - The video goes in parts of 10 MB, the last taking the rest; a smaller one goes whole. TikTok then processes it, and the minute check (`status`) follows it to `PUBLISH_COMPLETE`.
  - The remote id is TikTok's `publish_id`. Only a post others can see gets a link (`https://www.tiktok.com/@<username>/video/<id>`); an "Only me" post has none.
  - The cover frame is sent (`video_cover_timestamp_ms`).
- **Never twice:** the upload is kept in the cache for a day, by the target's id, before the first byte leaves. An upload cut short made nothing, so a retry sends the video again; one that arrived whole is found by its `publish_id`.
- **Text:** cut at 2,200 characters, counted as TikTok counts them (an emoji is two).
- **Not in TikTok's API:** delete (assisted: the creator deletes the post in TikTok), edits, and numbers. The hourly task never asks TikTok for numbers (`gives_numbers`), so its targets show none.
- **Errors:** an outage or too many calls is `network`; an ended token or a removed approval, `signInExpired`; anything else, `rejectedByPlatform`, with a sentence for the codes a creator can act on (too many posts today, account not private, privacy not offered). An error code can come with HTTP 200: the adapter reads the body.

## 6. Running locally

These commands work once the tag `backend-v0` exists.

```sh
cd backend
cp .env.example .env
docker compose up -d --wait db redis s3   # Podman: export DOCKER_HOST=unix:///run/user/$UID/podman/podman.sock
uv sync
uv run python manage.py migrate
uv run python manage.py shell -c "from pushit.core.storage import ensure_bucket; ensure_bucket()"  # once: the S3 stand-in starts empty
uv run python manage.py runserver 0.0.0.0:8000
uv run celery -A config worker -B -l info  # worker and beat, in another terminal
uv run pytest
```

The app talks to it from the emulator with:

```sh
flutter run --dart-define=DATA_SOURCE=remote --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`DATA_SOURCE=fake` (the default) keeps the scenarios.

- **On the API:**
  - `API_BASE_URL` defaults to `http://10.0.2.2:8000`, the emulator's view of the computer.
  - The Developer menu offers no scenarios.
  - Every repository is remote (`Dependencies.remote` in `lib/data/dependencies.dart`); connectivity, the time zone and the photo picker are the device's.
- **A phone over USB:** run `adb reverse tcp:8000 tcp:8000` and use `API_BASE_URL=http://localhost:8000`.
- **Uploading a video** sends its parts straight to storage, at the links the server signs for `S3_ENDPOINT_URL` (`localhost:9000` locally). Run `adb reverse tcp:9000 tcp:9000` on the emulator or the phone; the link's host is signed, so the app can't rewrite it.
  - To give the emulator a video: `adb push clip.mp4 /sdcard/Movies/`, then `adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Movies/clip.mp4`.
  - The photo picker hides file names: D2 shows the media id (`1000000035.mp4`).
- **Connecting an account** (OAuth) needs the device's browser to reach the server too. On the emulator, `localhost` in Chrome is the emulator itself. So run `adb reverse tcp:8000 tcp:8000` there as well, keep `OAUTH_REDIRECT_BASE_URL=http://localhost:8000`, and use `API_BASE_URL=http://localhost:8000`.
- **Plain HTTP** is allowed only in debug builds, and only to `10.0.2.2` and `localhost` (`android/app/src/debug/res/xml/network_security_config.xml`). Release builds need HTTPS.
- **Emails** (verification, password reset) are printed in the `runserver` terminal; open their links in a browser.

**Google sign-in** ("Continue with Google", A5 and A6) needs one Google Cloud project with two OAuth clients, and the same Web client id on both sides. The Firebase project's (README) will do:
1. In the Google Cloud console, under Google Auth Platform, fill in the branding (app name, support email) and the audience. Sign-in asks only for the `openid`, email and profile scopes, which need no review.
2. Create a client of type **Web application**, for example "pushIt API". Its client id (`<number>-<id>.apps.googleusercontent.com`) is the one both sides use; it needs no redirect URI, and its secret is not used.
3. Create a client of type **Android**, with the package name `app.pushit.pushit` and the SHA-1 of the key that signs the build. Make one per key: the debug key (`keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android`), the upload key, and Google Play's app signing key (Play Console, App integrity).
4. The server accepts ID tokens whose audience is that Web client: `GOOGLE_CLIENT_IDS=<web client id>` in `backend/.env` (or `.env.prod`). Empty turns Google sign-in off.
5. The app asks Google for a token for that Web client:

   ```sh
   flutter run --dart-define=DATA_SOURCE=remote --dart-define=API_BASE_URL=http://10.0.2.2:8000 \
     --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>
   ```

- Without `GOOGLE_SERVER_CLIENT_ID`, as in CI, "Continue with Google" on the API fails at once with the generic error. The fakes ignore it.
- The device needs Google Play services and a Google account: on the emulator, a system image with Google Play or Google APIs.
- Android's Credential Manager reports a missing or wrong Android client (package name, SHA-1) as a cancel: the chooser closes and nothing happens. Check the client first when that happens.

**Real YouTube** (§5) needs its own Google Cloud project, apart from Google sign-in's: disconnecting YouTube revokes everything the project has for that account.
1. Enable **YouTube Data API v3**.
2. Under Google Auth Platform, fill in the branding and choose **External**. Keep the app in Testing, and add each Google account that will connect as a test user (100 at most).
3. Under Data Access, add the scope `https://www.googleapis.com/auth/youtube`.
4. Create a client of type **Web application** with the redirect URI `http://localhost:8000/oauth/youtube/callback` (`OAUTH_REDIRECT_BASE_URL` and `/oauth/youtube/callback`).
5. Set `YOUTUBE_CLIENT_ID` and `YOUTUBE_CLIENT_SECRET` in `backend/.env`, then restart the API, the worker and beat.

- Google shows a warning that it hasn't verified the app: expected in Testing.
- In Testing, Google ends each sign-in after 7 days: the creator reconnects.
- Uploads are private unless `YOUTUBE_PRIVACY` says `unlisted` or `public`.
- Before a public server gets the keys: the app link of `docs/API.md` §4.2, the server's own redirect URI, and Google's verification of the app.

**Real Instagram** (§5) needs a Meta app owned by a business portfolio, and a creator or business account:
1. On developers.facebook.com, create an app with the use case to manage messages and content on Instagram, set up with **Unified login**.
2. Under App roles, add each Instagram account that will connect as a tester. Its owner accepts under Settings, Website permissions on Instagram.
3. Make a login configuration for a system-user token, with `instagram_basic`, `instagram_content_publish`, `instagram_manage_insights` and, where Meta offers it, `instagram_manage_contents`.
4. Meta sends creators back to public `https://` addresses only: a tunnel to the local API, with `OAUTH_REDIRECT_BASE_URL` set to its address. Save `<that address>/oauth/instagram/callback` as the configuration's redirect URL. YouTube's own redirect URI doesn't match meanwhile.
5. Set `META_APP_ID`, `META_APP_SECRET` (both under App settings, Basic) and `META_LOGIN_CONFIG_ID` in `backend/.env`, then restart the API, the worker and beat.

- Every post is public: test on an account with no followers.
- Before a public server gets the keys: the app link of `docs/API.md` §4.2, Meta's app review and its business verification.

**Real Bluesky** (§5) needs only a Bluesky account with a confirmed e-mail:
1. Set `BLUESKY_ENABLED=true` in `backend/.env`, then restart the API, the worker and beat.
2. In Bluesky, make an app password: Settings, Privacy and security, App passwords.
3. In the app, connect Bluesky: pushIt's page opens in the browser and asks for the handle and the app password.

- Every post is public: test on an account with no followers.
- The page is served by the API itself, so the phone reaches it as it reaches the API (`adb reverse tcp:8000 tcp:8000`). No tunnel is needed.

**Real TikTok** (§5) needs a TikTok developer app and a public page that TikTok sends creators back to:
1. Make a public GitHub repository with GitHub Pages on, and put the three files of `tool/tiktok_pages/` in it. Its address, ending with `/`, is the redirect URI; `privacy.html` and `terms.html` are the links TikTok's form asks for.
2. On developers.tiktok.com, create an app of type **Web** with **Login Kit** and the **Content Posting API**, Direct Post on. Add the redirect URI under Login Kit, exactly as it is.
3. Make a sandbox for it, and add the TikTok account that will connect as a target user. Set that account to private in TikTok.
4. Set `TIKTOK_CLIENT_KEY`, `TIKTOK_CLIENT_SECRET` (the sandbox's, under its credentials) and `TIKTOK_REDIRECT_URI` in `backend/.env`, then restart the API, the worker and beat.
5. With the phone on USB and `adb reverse tcp:8000 tcp:8000`, connect TikTok in the app. The page opens the laptop's server on the phone's own `localhost`.

- Every post is "Only me" until TikTok audits pushIt; then `TIKTOK_AUDITED=true` offers the account's other choices.
- For a server online: change `SERVER` in `index.html` to its address.

**Caption suggestions by a language model** (§5) need a service with OpenAI's chat completions. For example, Groq's free tier:
1. Make an API key at console.groq.com.
2. In `backend/.env`: `CAPTIONS_AI_URL=https://api.groq.com/openai/v1`, `CAPTIONS_AI_MODEL=` a model Groq lists, and `CAPTIONS_AI_KEY=` the key. Restart the API.

- Ollama on the same machine needs no key: `CAPTIONS_AI_URL=http://localhost:11434/v1` and a model it has pulled.
- The caption leaves for that service: say so before a public server sends real creators' captions there.

## 7. Testing

- **TDD**, as in `docs/CONVENTIONS.md` §7: write the failing test first.
- **Tests run against PostgreSQL, Redis and the S3 stand-in** from `compose.yaml`, never SQLite. Row locking with `skip_locked` behaves differently there.
- **Locally, the tests need** `ffmpeg` (media) and `pg_dump` and `pg_restore` 17 or newer (backups). On Fedora they come from `ffmpeg-free` and `postgresql`; on Debian or Ubuntu, from `ffmpeg` and `postgresql-client-17`. CI installs them.
- **Celery runs eagerly in unit tests.** One smoke test runs a real worker: schedule, tick, then published on the sandbox.
- **Time is frozen with `time-machine`.** The reference instant matches the app's tests: Thu 12 Nov 2026, 15:48.
- **The shared contract files** in `docs/api/` are read by both pytest and `flutter test` (`docs/API.md` §5).

## 8. Production

One server runs `backend/compose.prod.yaml`:

| Service | Role |
|---|---|
| `caddy` | HTTPS for `DOMAIN`, with automatic certificates; redirects HTTP to HTTPS; sends HSTS; serves the admin's static files (`deploy/Caddyfile`) |
| `migrate` | Runs once per deploy, before the API: `migrate`, then `collectstatic` into the volume Caddy serves |
| `api` | gunicorn, the image's command, set in `backend/gunicorn.conf.py`. Healthy once `/api/v1/health` reaches the database. One log line per request: method, path without the query string (OAuth codes travel there), status, size and time; the health check is left out. An email link's uid and token, which are in its path, show as `…` there and in `django.request`'s warnings (`pushit.core.secret_paths`). |
| `worker`, `beat` | Celery |
| `db`, `redis` | Postgres 17 and Redis on the internal network only, with no published port |

Videos live in S3-compatible storage, not on the server. The steps below are for Cloudflare R2; the demo server uses DigitalOcean Spaces in the same way (the same `S3_*` variables, with its endpoint and region).

**Storage (Cloudflare R2):**
1. In the Cloudflare dashboard, under R2, create two buckets: `pushit-videos` (`S3_BUCKET`) and `pushit-backups` (`S3_BACKUP_BUCKET`). Keep both private: no public access and no custom domain, as signed links work only on the S3 API endpoint.
2. Create an R2 API token with **Object Read & Write**, limited to those two buckets. Its Access Key ID and Secret Access Key, shown once, are `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY`.
3. Set `S3_ENDPOINT_URL` to the account's S3 API endpoint, `https://<account id>.r2.cloudflarestorage.com`, or `https://<account id>.eu.r2.cloudflarestorage.com` for buckets in the EU jurisdiction. `S3_REGION` stays `auto`, its default.

Production refuses to start without the endpoint and the key pair. Then:
- **No CORS rule:** no browser reaches the buckets. The app uploads with Android's HTTP client; the server probes each video and hands platforms signed links.
- **No lifecycle rule:** the server aborts uploads left unfinished for 24 hours, deletes a video 7 days after its last publish, and keeps 14 backups.
- **Uploads:** the app's parts are 8 MiB, all the same size but the last; R2 needs at least 5 MiB for every part but the last. Each part's link signs its length and lasts an hour.
- **Checksums:** botocore 1.36 and later add CRC32 checksums to uploads by default, in forms R2 does not all implement. So the client sends one only when an operation requires it (`pushit/core/storage.py`); SigV4's signed SHA-256 still guards each body. Signed links never carry one.

**Deploying:**
1. Copy `backend/.env.prod.example` to `backend/.env.prod` on the server and fill it in. `.env.prod` is git-ignored.
2. Point `DOMAIN`'s DNS at the server and open ports 80 and 443.
3. Run, from `backend/`:

   ```sh
   docker compose -f compose.prod.yaml --env-file .env.prod up -d --build --wait
   ```

`DOMAIN` sets the allowed host and `PUBLIC_BASE_URL`, so the links in emails use it.

**Email** (verification, password reset, alerts):
1. With any provider that offers SMTP, verify the domain you send from (its SPF and DKIM records), and get an SMTP user and password.
2. Set, in `.env.prod`:

   ```sh
   EMAIL_URL=smtp+tls://<user>:<password>@<smtp host>:587
   DEFAULT_FROM_EMAIL=pushIt <no-reply@example.com>
   ```

- `smtp+tls://` is STARTTLS, on port 587; `smtp+ssl://` is TLS from the first byte, on port 465. `smtps://` is STARTTLS too, despite its name.
- Percent-encode the user and the password: `@` is `%40`, `/` is `%2F`, `:` is `%3A`.
- Production refuses to start with `EMAIL_URL` set and no `DEFAULT_FROM_EMAIL`. Alerts and server errors come from the same address.
- The two emails go out while the request waits, with a 10-second network timeout (`EMAIL_TIMEOUT`). A provider that fails is logged, not raised: registering still succeeds, and the creator can resend the verification or ask for another reset.
- Until `EMAIL_URL` is set, every email goes to the API's and the worker's logs.

**Before deploying a change to the stack,** run `tool/smoke_prod.sh`. It builds the stack locally with throwaway secrets, behind Caddy on ports 8080 and 8443 with Caddy's local certificate. It then checks:
- health, the HTTP redirect, HSTS, the admin page and its static files
- that migrations ran, `pg_dump` in the worker reaches the database, and the worker answers
- that the database and Redis are not published

Finally it removes the stack and its volumes. With Podman, set `DOCKER_HOST` as in §6.

**Backups:**
- Every night at 03:00 UTC, beat runs `pushit.core.tasks.back_up_database`. It runs `pg_dump` (custom format) and uploads the dump to `S3_BACKUP_BUCKET`, as `backups/pushit-<UTC time>.dump`.
- Only the newest 14 dumps stay (`BACKUPS_KEPT`).
- Production refuses to start without `S3_BACKUP_BUCKET`. Elsewhere, leaving it empty turns backups off.
- **To restore a dump:**
  1. Download it from the backup bucket.
  2. Run, from `backend/`:

     ```sh
     docker compose -f compose.prod.yaml --env-file .env.prod stop api worker beat
     docker compose -f compose.prod.yaml --env-file .env.prod exec -T db \
       pg_restore --clean --if-exists --no-owner -U pushit -d pushit < pushit-2026-12-06T0300Z.dump
     docker compose -f compose.prod.yaml --env-file .env.prod start api worker beat
     ```

**Monitoring (spec R4):**
- **Late targets:**
  - still `scheduled` 5 minutes after their time
  - still `uploading` an hour after it, which is past every attempt and the last look
  - still `processing` 6 hours after it
  - A retry sets the time again.
- **The workers alert:**
  - Every minute, beat runs `publishing.alert_late_targets`. Through `core.alerts`, it sends one message listing up to 10 late targets and the total count.
  - It sends again only once the oldest late target changes or a day passes, so an outage sends one message, not hundreds.
  - Django also mails `ADMIN_EMAILS` a server error.
  - The alerts carry ids and times only, never creator content.
  - Until `EMAIL_URL` is set, alerts and emails go to the API's and the worker's logs only.
- **An outside monitor:** point any uptime monitor at `GET /api/v1/health/publishing`. It answers `200 {"late": 0}`, or `503 {"late": n}` while a post is late. It sees what the workers can't: beat or every worker being down.

**The demo server** (the course hand-in), as it runs on 2026-12-13:
- One DigitalOcean droplet runs `compose.prod.yaml` with `DJANGO_SETTINGS_MODULE=config.settings.demo`: production's settings and checks, with the sandbox platforms and purchases on. Its posts never leave it.
- `DOMAIN` is a free DuckDNS name, `pushit-ensia.duckdns.org`; Caddy gets its certificate.
- Storage is DigitalOcean Spaces (region `fra1`): a videos bucket and a backups bucket, with a Spaces key in the `S3_*` variables.
- Email goes through Mailjet on port 2525: DigitalOcean blocks outgoing 25, 465 and 587. So `EMAIL_URL` is `smtp+tls://<key>:<secret>@in-v3.mailjet.com:2525`.
- To deploy a new `main`: copy the tree to the server (for example `git archive main | ssh <server> tar -x -C <folder>`), then run the `up -d --build --wait` command above from its `backend/`. `.env.prod` stays on the server.
- The demo APK points at it (README, The demo APK).

**Still to come (Phase 4):**
- the privacy and data-deletion pages
- a release build on the production URL
