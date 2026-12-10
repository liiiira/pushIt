import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/remote/device_connectivity_repository.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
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

/// The creator closes Google's account chooser.
final class _ClosedChooser implements GoogleIdTokenSource {
  const new();

  @override
  Future<String> idToken() async => throw const CanceledFailure();
}

void main() {
  test('every repository is on the API; there is no scenario', () async {
    final bus = RefreshBus();
    addTearDown(bus.dispose);

    final dependencies = Dependencies.remote(
      apiBaseUrl: 'http://localhost:1',
      clock: const SystemClock(),
      refreshBus: bus,
      session: MemorySessionStore(),
      push: const PushUnavailable(),
    );

    expect(dependencies.scenario, isNull);
    expect(dependencies.auth, isA<RemoteAuthRepository>());
    expect(dependencies.accounts, isA<RemoteAccountsRepository>());
    expect(dependencies.media, isA<RemoteMediaRepository>());
    expect(dependencies.posts, isA<RemotePostsRepository>());
    expect(
      dependencies.captionSuggestions,
      isA<RemoteCaptionSuggestionsRepository>(),
    );
    expect(dependencies.activity, isA<RemoteActivityRepository>());
    expect(dependencies.subscription, isA<RemoteSubscriptionRepository>());
    expect(
      dependencies.notificationSettings,
      isA<RemoteNotificationSettingsRepository>(),
    );
    expect(dependencies.referral, isA<RemoteReferralRepository>());
    expect(dependencies.feedback, isA<RemoteFeedbackRepository>());
    expect(dependencies.connectivity, isA<DeviceConnectivityRepository>());
    expect(dependencies.pushTokens, isA<RemotePushTokenRepository>());
  });

  test('Continue with Google goes through the given Google sign-in', () async {
    final bus = RefreshBus();
    addTearDown(bus.dispose);

    final dependencies = Dependencies.remote(
      apiBaseUrl: 'http://localhost:1',
      clock: const SystemClock(),
      refreshBus: bus,
      session: MemorySessionStore(),
      push: const PushUnavailable(),
      google: const _ClosedChooser(),
    );

    await expectLater(
      dependencies.auth.signInWithGoogle(),
      throwsA(const CanceledFailure()),
    );
  });
}
