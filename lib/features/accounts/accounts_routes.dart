import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/features/accounts/presentation/pages/account_detail_page.dart';
import 'package:pushit/features/accounts/presentation/pages/accounts_page.dart';
import 'package:pushit/features/accounts/presentation/pages/add_account_page.dart';

/// C1 accounts (the Accounts tab), C2 add account and C4 account detail.
/// C3, C5 and C6 are sheets and dialogs, not routes.
List<RouteBase> accountsRoutes({
  required GlobalKey<NavigatorState> rootNavigatorKey,
}) => [
  GoRoute(
    path: RoutePaths.accounts,
    builder: (_, _) => const AccountsPage(),
    routes: [
      GoRoute(
        path: RouteSegments.addAccount,
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, _) => const AddAccountPage(),
      ),
      GoRoute(
        path: RouteSegments.accountDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, state) => AccountDetailPage(
          accountId: state.pathParameters[RouteSegments.accountId]!,
        ),
      ),
    ],
  ),
];
