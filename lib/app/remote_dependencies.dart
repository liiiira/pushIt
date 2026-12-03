import 'package:pushit/core/clock.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/data/remote/device_time_zone.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_auth_repository.dart';

/// The app on the API, until B7 adds `Dependencies.remote`: sign-in is real,
/// everything else still runs on empty fakes ([Scenario.firstUse]).
///
/// Each remote repository replaces its fake here as its slice lands; B7
/// moves the composition into `Dependencies.remote` and this file goes.
Dependencies remoteDependencies({
  required String apiBaseUrl,
  required Clock clock,
  required RefreshBus refreshBus,
  SessionStore? session,
}) {
  final store = session ?? SecureSessionStore();
  final api = ApiClient(baseUrl: apiBaseUrl, session: store);
  final fakes = Dependencies.fake(scenario: Scenario.firstUse, clock: clock);
  return Dependencies(
    clock: clock,
    auth: RemoteAuthRepository(
      api: api,
      session: store,
      refreshBus: refreshBus,
      timeZone: deviceTimeZone,
    ),
    accounts: fakes.accounts,
    media: fakes.media,
    posts: fakes.posts,
    captionSuggestions: fakes.captionSuggestions,
    activity: fakes.activity,
    subscription: fakes.subscription,
    notificationSettings: fakes.notificationSettings,
    referral: fakes.referral,
    feedback: fakes.feedback,
    connectivity: fakes.connectivity,
    pushTokens: fakes.pushTokens,
  );
}
