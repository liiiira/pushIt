import 'package:flutter/foundation.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/data/remote/device_connectivity_repository.dart';
import 'package:pushit/data/remote/device_time_zone.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/purchase_token_source.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/data/remote/remote_accounts_repository.dart';
import 'package:pushit/data/remote/remote_activity_repository.dart';
import 'package:pushit/data/remote/remote_auth_repository.dart';
import 'package:pushit/data/remote/remote_feedback_repository.dart';
import 'package:pushit/data/remote/remote_notification_settings_repository.dart';
import 'package:pushit/data/remote/remote_push_token_repository.dart';
import 'package:pushit/data/remote/remote_referral_repository.dart';
import 'package:pushit/data/remote/remote_subscription_repository.dart';

/// The app on the API, until B7 adds `Dependencies.remote`: A's repositories
/// are real (sign-in, accounts, plan, referral, activity, notification
/// settings, feedback, push tokens) and connectivity is the device's; B's
/// still run on empty fakes ([Scenario.firstUse]).
///
/// Debug builds buy plans with sandbox tokens, which only a dev server with
/// `BILLING_SANDBOX` accepts; release builds wait for Google Play billing.
///
/// Each remote repository replaces its fake here as its slice lands; B7
/// moves the composition into `Dependencies.remote` and this file goes.
Dependencies remoteDependencies({
  required String apiBaseUrl,
  required Clock clock,
  required RefreshBus refreshBus,
  required PushMessages push,
  SessionStore? session,
}) {
  final store = session ?? SecureSessionStore();
  final api = ApiClient(baseUrl: apiBaseUrl, session: store);
  final fakes = Dependencies.fake(scenario: Scenario.firstUse, clock: clock);
  final auth = RemoteAuthRepository(
    api: api,
    session: store,
    refreshBus: refreshBus,
    timeZone: deviceTimeZone,
    pushToken: push.token,
  );
  return Dependencies(
    clock: clock,
    auth: auth,
    accounts: RemoteAccountsRepository(
      api: api,
      refreshBus: refreshBus,
      users: auth.watchUser(),
    ),
    media: fakes.media,
    posts: fakes.posts,
    captionSuggestions: fakes.captionSuggestions,
    activity: RemoteActivityRepository(
      api: api,
      refreshBus: refreshBus,
      users: auth.watchUser(),
    ),
    subscription: RemoteSubscriptionRepository(
      api: api,
      refreshBus: refreshBus,
      users: auth.watchUser(),
      purchases: kDebugMode
          ? const SandboxPurchases()
          : const PurchasesUnavailable(),
    ),
    notificationSettings: RemoteNotificationSettingsRepository(api),
    referral: RemoteReferralRepository(api),
    feedback: RemoteFeedbackRepository(api),
    connectivity: DeviceConnectivityRepository(),
    pushTokens: RemotePushTokenRepository(api),
  );
}
