import 'package:go_router/go_router.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/features/settings/presentation/pages/appearance_page.dart';
import 'package:pushit/features/settings/presentation/pages/feedback_page.dart';
import 'package:pushit/features/settings/presentation/pages/invite_page.dart';
import 'package:pushit/features/settings/presentation/pages/notification_settings_page.dart';
import 'package:pushit/features/settings/presentation/pages/settings_page.dart';

/// H1 settings, H4 notifications, H5 invite, H6 feedback and the Appearance
/// page, full screen. H7 is a dialog. [children] are other features' routes
/// nested under `/settings`, composed by the app router.
List<RouteBase> settingsRoutes({List<RouteBase> children = const []}) => [
  GoRoute(
    path: RoutePaths.settings,
    builder: (_, _) => const SettingsPage(),
    routes: [
      GoRoute(
        path: RouteSegments.notifications,
        builder: (_, _) => const NotificationSettingsPage(),
      ),
      GoRoute(
        path: RouteSegments.invite,
        builder: (_, _) => const InvitePage(),
      ),
      GoRoute(
        path: RouteSegments.feedback,
        builder: (_, _) => const FeedbackPage(),
      ),
      GoRoute(
        path: RouteSegments.appearance,
        builder: (_, _) => const AppearancePage(),
      ),
      ...children,
    ],
  ),
];
