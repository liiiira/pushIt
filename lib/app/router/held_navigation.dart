import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:pushit/app/router/app_redirect.dart';
import 'package:pushit/app/router/route_paths.dart';

/// Holds a navigation that the access rules block, and replays it with its
/// `extra` once the user reaches an app screen that allows it. G1's push to
/// G2 on a cold start is one: it lands on the splash or sign-in first.
///
/// go_router drops `extra` on a redirect, so a `?from=` query would lose
/// G2's ticked steps; the hold keeps them. It sits in the redirect, as
/// `onEnter` would make every navigation async (a blank first frame).
///
/// - Only a new navigation is held. A redirect re-running on the current
///   screen after an access change (signing out on Settings) is not.
/// - Only an app screen is held, never the splash, onboarding or an auth
///   screen.
/// - The replay is a push on top of where the redirects lead (home), so
///   closing the screen goes back there, as when Home opens it. A tab's
///   own root is gone to instead: pushed, it would show over Home while
///   the bottom bar still highlights Home.
final class HeldNavigation {
  new(this._access);

  final ValueListenable<AppAccess> _access;
  GoRouter? _router;
  ({Uri uri, Object? extra})? _held;

  static const Set<String> _entryScreens = {
    RoutePaths.root,
    RoutePaths.splash,
    RoutePaths.onboarding,
    RoutePaths.signIn,
    RoutePaths.register,
    RoutePaths.resetPassword,
    RoutePaths.verifyEmail,
  };

  static const Set<String> _tabRoots = {
    RoutePaths.home,
    RoutePaths.calendar,
    RoutePaths.library,
    RoutePaths.accounts,
  };

  /// The router's top-level redirect: [appRedirect], remembering a new
  /// navigation to an app screen that it blocks.
  String? redirect(BuildContext context, GoRouterState state) {
    final path = state.uri.path;
    final to = appRedirect(path, _access.value);
    if (to != null && !_entryScreens.contains(path) && !_isRerun(state.uri)) {
      _held = (uri: state.uri, extra: state.extra);
    }
    return to;
  }

  /// Starts replaying on [router]'s route changes. Call once.
  void attach(GoRouter router) {
    _router = router;
    router.routerDelegate.addListener(_onRouteChanged);
  }

  void _onRouteChanged() {
    final router = _router;
    final held = _held;
    if (router == null || held == null) return;
    final here = router.routerDelegate.currentConfiguration.uri.path;
    if (_entryScreens.contains(here) || _isBlocked(here)) return;
    if (_isBlocked(held.uri.path)) return;
    _held = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final location = held.uri.toString();
      if (_tabRoots.contains(held.uri.path)) {
        router.go(location, extra: held.extra);
      } else {
        unawaited(router.push<Object?>(location, extra: held.extra));
      }
    });
  }

  /// Whether [uri] is the redirects re-running on where the user already
  /// is after an access change: the top of the stack, or its base under
  /// pushed screens. At launch the stack is empty.
  bool _isRerun(Uri uri) {
    final router = _router;
    if (router == null) return false;
    final stack = router.routerDelegate.currentConfiguration;
    if (stack.isEmpty) return false;
    return uri == stack.uri || uri == router.state.uri;
  }

  bool _isBlocked(String path) => appRedirect(path, _access.value) != null;
}
