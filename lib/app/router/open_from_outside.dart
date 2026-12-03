import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:pushit/app/router/route_paths.dart';

/// Opens [location] from outside the app's own navigation: a push tap, or
/// a navigation held until sign-in.
///
/// A tab's root is gone to, so the tab opens highlighted. Any other screen
/// is pushed over the current one, as Home opens it, so closing it goes
/// back.
void openFromOutside(GoRouter router, String location, {Object? extra}) {
  if (RoutePaths.tabRoots.contains(Uri.parse(location).path)) {
    router.go(location, extra: extra);
  } else {
    unawaited(router.push<Object?>(location, extra: extra));
  }
}
