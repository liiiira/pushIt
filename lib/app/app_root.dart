import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app.dart';
import 'package:pushit/app/kept_videos_coordinator.dart';
import 'package:pushit/app/push/push_coordinator.dart';
import 'package:pushit/app/refresh_on_reconnect.dart';
import 'package:pushit/app/refresh_on_resume.dart';
import 'package:pushit/app/router/app_access_notifier.dart';
import 'package:pushit/app/router/app_router.dart';
import 'package:pushit/app/router/open_from_outside.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/dev_tools.dart';
import 'package:pushit/core/images/kept_frame_image.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/data/dependencies.dart';
import 'package:pushit/data/fake/fake_posts_repository.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';
import 'package:pushit/data/remote/http/refresh_bus.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';

/// The app on one fake-data scenario: its [Dependencies], the access the
/// router guards with, and the router, built together so the Developer
/// menu can switch scenario at runtime ([DevTools]).
///
/// With [remoteApiBaseUrl] the app runs on the API instead, with no
/// scenarios (`DATA_SOURCE=remote` in `main.dart`).
class AppRoot extends StatefulWidget {
  const new({
    required this.preferences,
    required this.clock,
    required this.initialScenario,
    this.remoteApiBaseUrl,
    this.push,
    this.google,
    super.key,
  });

  final AppPreferences preferences;
  final Clock clock;
  final Scenario initialScenario;

  /// The API's address (`API_BASE_URL`), or `null` for the fakes.
  final String? remoteApiBaseUrl;

  /// Push on the device (`startFirebasePush`); none on the fakes, or when
  /// Firebase is not set up.
  final PushMessages? push;

  /// "Continue with Google" on the device (`GoogleIdTokenSource.forServer`);
  /// unavailable without it.
  final GoogleIdTokenSource? google;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> implements DevTools {
  // Built in initState, rebuilt together on each scenario switch.
  late _Session _session;

  @override
  void initState() {
    super.initState();
    _session = _Session.start(widget.initialScenario, widget);
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  List<String> get scenarioNames => [
    for (final scenario in Scenario.values) scenario.name,
  ];

  @override
  String get scenarioName => _session.scenario?.name ?? '';

  @override
  Future<void> switchScenario(String name) async {
    final wasSignedIn = _session.access.value.isSignedIn;
    final next = _Session.start(Scenario.fromName(name), widget);
    if (wasSignedIn) await next.dependencies.auth.signInWithGoogle();
    if (!mounted) return next.dispose();
    final previous = _session;
    setState(() => _session = next);
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  @override
  Future<String> simulateAssistedReminder() async {
    const postId = FixtureIds.behindTheDesk;
    const platform = PlatformId.instagram;
    final posts = _session.dependencies.posts;
    if (posts is FakePostsRepository) {
      await posts.triggerAssistedReminder(postId, platform);
    }
    return RoutePaths.assistedFor(postId, platform.name);
  }

  @override
  Widget build(BuildContext context) => PushItApp(
    key: ValueKey(_session.scenario),
    dependencies: _session.dependencies,
    preferences: widget.preferences,
    router: _session.router,
    // Scenarios exist only on the fakes.
    devTools: kDebugMode && _session.scenario != null ? this : null,
  );
}

/// One scenario's fakes, or the API, with the access and router built on it.
final class _Session {
  new _({
    required this.scenario,
    required this.dependencies,
    required this.access,
    required this.router,
    this.onDispose = const [],
  });

  factory start(Scenario scenario, AppRoot root) {
    final apiBaseUrl = root.remoteApiBaseUrl;
    if (apiBaseUrl != null) return _Session.remote(apiBaseUrl, root);
    return _Session.around(
      scenario,
      Dependencies.fake(scenario: scenario, clock: root.clock),
      root,
    );
  }

  factory remote(String apiBaseUrl, AppRoot root) {
    final refreshBus = RefreshBus();
    final onResume = refreshOnResume(refreshBus);
    final push = root.push ?? const PushUnavailable();
    final dependencies = Dependencies.remote(
      apiBaseUrl: apiBaseUrl,
      clock: root.clock,
      refreshBus: refreshBus,
      push: push,
      google: root.google ?? const GoogleSignInUnavailable(),
    );
    final onReconnect = refreshOnReconnect(
      refreshBus,
      dependencies.connectivity.watchOnline(),
    );
    final cleanUps = <void Function()>[
      onResume.dispose,
      () => unawaited(onReconnect.cancel()),
      () => unawaited(refreshBus.dispose()),
    ];
    final session = _Session.around(
      null,
      dependencies,
      root,
      onDispose: cleanUps,
    );
    final coordinator = PushCoordinator(
      messages: push,
      tokens: dependencies.pushTokens,
      users: dependencies.auth.watchUser(),
      refreshBus: refreshBus,
      open: (location) => openFromOutside(session.router, location),
    )..start();
    cleanUps.insert(0, coordinator.dispose);
    final videos = KeptVideosCoordinator(
      videos: dependencies.assistedVideos,
      posts: dependencies.posts.watchPosts,
      users: dependencies.auth.watchUser(),
    )..start();
    cleanUps.insert(0, videos.dispose);
    // The kept frames go with the rest of the kept data.
    final frames = dependencies.auth
        .watchUser()
        .where((user) => user == null)
        .listen((_) => unawaited(clearKeptFrames()));
    cleanUps.insert(0, () => unawaited(frames.cancel()));
    return session;
  }

  factory around(
    Scenario? scenario,
    Dependencies dependencies,
    AppRoot root, {
    List<void Function()> onDispose = const [],
  }) {
    final access = AppAccessNotifier(
      preferences: root.preferences,
      auth: dependencies.auth,
    );
    return _Session._(
      scenario: scenario,
      dependencies: dependencies,
      access: access,
      router: buildAppRouter(access: access),
      onDispose: onDispose,
    );
  }

  /// The fake scenario; `null` on the API.
  final Scenario? scenario;
  final Dependencies dependencies;
  final List<void Function()> onDispose;
  final AppAccessNotifier access;
  final GoRouter router;

  void dispose() {
    router.dispose();
    access.dispose();
    for (final cleanUp in onDispose) {
      cleanUp();
    }
  }
}
