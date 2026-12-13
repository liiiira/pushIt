import 'package:flutter/foundation.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/data/fake/fake_accounts_repository.dart';
import 'package:pushit/data/fake/fake_activity_repository.dart';
import 'package:pushit/data/fake/fake_assisted_video_repository.dart';
import 'package:pushit/data/fake/fake_auth_repository.dart';
import 'package:pushit/data/fake/fake_caption_suggestions_repository.dart';
import 'package:pushit/data/fake/fake_connectivity_repository.dart';
import 'package:pushit/data/fake/fake_database.dart';
import 'package:pushit/data/fake/fake_feedback_repository.dart';
import 'package:pushit/data/fake/fake_media_repository.dart';
import 'package:pushit/data/fake/fake_notification_settings_repository.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fake_push_token_repository.dart';
import 'package:pushit/data/fake/fake_referral_repository.dart';
import 'package:pushit/data/fake/fake_subscription_repository.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/data/local/kept_videos.dart';
import 'package:pushit/data/local/post_cache.dart';
import 'package:pushit/data/local/value_cache.dart';
import 'package:pushit/data/remote/device_connectivity_repository.dart';
import 'package:pushit/data/remote/device_time_zone.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/purchase_token_source.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/data/remote/remote_accounts_repository.dart';
import 'package:pushit/data/remote/remote_activity_repository.dart';
import 'package:pushit/data/remote/remote_auth_repository.dart';
import 'package:pushit/data/remote/remote_caption_suggestions_repository.dart';
import 'package:pushit/data/remote/remote_feedback_repository.dart';
import 'package:pushit/data/remote/remote_media_repository.dart';
import 'package:pushit/data/remote/remote_notification_settings_repository.dart';
import 'package:pushit/data/remote/remote_posts_repository.dart';
import 'package:pushit/data/remote/remote_push_token_repository.dart';
import 'package:pushit/data/remote/remote_referral_repository.dart';
import 'package:pushit/data/remote/remote_subscription_repository.dart';
import 'package:pushit/data/remote/video_picker.dart';
import 'package:pushit/domain/domain.dart';

/// Every repository the app needs, plus the [clock].
///
/// `AppRoot` builds it once per session and `PushItApp` exposes each
/// repository through `MultiRepositoryProvider`: [Dependencies.fake] for the
/// scenarios and tests, [Dependencies.remote] for the API.
final class Dependencies {
  const new({
    required this.clock,
    required this.auth,
    required this.accounts,
    required this.media,
    required this.posts,
    required this.captionSuggestions,
    required this.activity,
    required this.subscription,
    required this.notificationSettings,
    required this.referral,
    required this.feedback,
    required this.connectivity,
    required this.pushTokens,
    required this.assistedVideos,
    this.scenario,
  });

  /// In-memory fakes seeded for [scenario], sharing one state.
  ///
  /// [latency] overrides the scenario's latency (tests pass
  /// `Duration.zero`).
  factory fake({
    required Scenario scenario,
    required Clock clock,
    Duration? latency,
  }) {
    final database = FakeDatabase(
      scenario: scenario,
      clock: clock,
      latency: latency,
    );
    return Dependencies(
      clock: clock,
      scenario: scenario,
      auth: FakeAuthRepository(database),
      accounts: FakeAccountsRepository(database),
      media: FakeMediaRepository(database),
      posts: FakePostsRepository(database),
      captionSuggestions: FakeCaptionSuggestionsRepository(database),
      activity: FakeActivityRepository(database),
      subscription: FakeSubscriptionRepository(database),
      notificationSettings: FakeNotificationSettingsRepository(database),
      referral: FakeReferralRepository(database),
      feedback: FakeFeedbackRepository(database),
      connectivity: FakeConnectivityRepository(database),
      pushTokens: FakePushTokenRepository(database),
      assistedVideos: FakeAssistedVideoRepository(),
    );
  }

  /// Every repository on the API at [apiBaseUrl] (docs/API.md), sharing
  /// one [ApiClient], and the device's connectivity, time zone and photo
  /// picker.
  ///
  /// Debug builds, and release builds with `SANDBOX_PURCHASES`, buy plans
  /// with sandbox tokens, which only a server with `BILLING_SANDBOX` accepts
  /// (a dev or demo server); other release builds wait for Google Play
  /// billing. [google] gives "Continue with Google" its ID tokens.
  factory remote({
    required String apiBaseUrl,
    required Clock clock,
    required RefreshBus refreshBus,
    required PushMessages push,
    SessionStore? session,
    GoogleIdTokenSource google = const GoogleSignInUnavailable(),
  }) {
    final store = session ?? SecureSessionStore();
    final api = ApiClient(baseUrl: apiBaseUrl, session: store);
    final kept = SqliteValueCaches();
    final videos = KeptVideos();
    final auth = RemoteAuthRepository(
      api: api,
      session: store,
      refreshBus: refreshBus,
      timeZone: deviceTimeZone,
      google: google,
      pushToken: push.token,
    );
    return Dependencies(
      clock: clock,
      auth: auth,
      accounts: RemoteAccountsRepository(
        api: api,
        refreshBus: refreshBus,
        users: auth.watchUser(),
        keep: kept.named,
      ),
      media: RemoteMediaRepository(
        api: api,
        picker: PhotoPicker(),
        keep: videos.keep,
      ),
      posts: RemotePostsRepository(
        api: api,
        clock: clock,
        refreshBus: refreshBus,
        users: auth.watchUser(),
        cache: SqlitePostCache(),
      ),
      captionSuggestions: RemoteCaptionSuggestionsRepository(api: api),
      activity: RemoteActivityRepository(
        api: api,
        refreshBus: refreshBus,
        users: auth.watchUser(),
        keep: kept.named,
      ),
      subscription: RemoteSubscriptionRepository(
        api: api,
        refreshBus: refreshBus,
        users: auth.watchUser(),
        keep: kept.named,
        purchases: purchaseTokenSourceFor(
          isDebug: kDebugMode,
          isDemo: const bool.fromEnvironment('SANDBOX_PURCHASES'),
        ),
      ),
      notificationSettings: RemoteNotificationSettingsRepository(api),
      referral: RemoteReferralRepository(api),
      feedback: RemoteFeedbackRepository(api),
      connectivity: DeviceConnectivityRepository(),
      pushTokens: RemotePushTokenRepository(api),
      assistedVideos: videos,
    );
  }

  final Clock clock;

  /// The fake scenario; `null` for real backends.
  final Scenario? scenario;
  final AuthRepository auth;
  final AccountsRepository accounts;
  final MediaRepository media;
  final PostsRepository posts;
  final CaptionSuggestionsRepository captionSuggestions;
  final ActivityRepository activity;
  final SubscriptionRepository subscription;
  final NotificationSettingsRepository notificationSettings;
  final ReferralRepository referral;
  final FeedbackRepository feedback;
  final ConnectivityRepository connectivity;
  final PushTokenRepository pushTokens;

  /// The phone's copies of uploaded videos, for assisted posting (G2).
  final AssistedVideoRepository assistedVideos;
}
