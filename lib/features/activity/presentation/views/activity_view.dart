import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/accounts.dart';
import 'package:pushit/features/activity/domain/group_activity_by_day.dart';
import 'package:pushit/features/activity/presentation/cubit/activity_cubit.dart';
import 'package:pushit/features/activity/presentation/widgets/activity_row.dart';

/// B3, with the empty, loading (I2) and error (I3) states.
class ActivityView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocListener<ActivityCubit, ActivityState>(
      listenWhen: (previous, current) =>
          current.actionFailure != null &&
          previous.actionFailure != current.actionFailure,
      listener: (context, state) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.activityRetryFailed))),
      child: Scaffold(
        backgroundColor: context.colors.bg,
        appBar: AppTopBar(title: l10n.activityTitle),
        body: BlocBuilder<ActivityCubit, ActivityState>(
          builder: (context, state) => switch (state.status) {
            ViewStatus.failure => ErrorStateView(
              onRetry: context.read<ActivityCubit>().reloadTapped,
            ),
            ViewStatus.empty => EmptyStateView(
              icon: LucideIcons.bell,
              title: l10n.activityEmptyTitle,
              message: l10n.activityEmptyMessage,
            ),
            ViewStatus.ready => _ActivityList(state: state),
            ViewStatus.initial || ViewStatus.loading => const SkeletonList(),
          },
        ),
      ),
    );
  }
}

class _ActivityList extends StatelessWidget {
  const new({required this.state});

  final ActivityState state;

  /// Retries; a platform whose sign-in ran out asks to reconnect first
  /// (C5), as F4 does.
  /// What tapping [item] opens, as its push does: an assisted reminder's
  /// posting steps (G2), and the post (F2) of any other event about one.
  /// Once posted, G2 says there is nothing left to do.
  VoidCallback? _opening(BuildContext context, ActivityItem item) =>
      switch (item) {
        ActivityItem(
          kind: ActivityKind.assistedReminder,
          :final postId?,
          :final platform?,
        ) =>
          () => unawaited(
            context.push(RoutePaths.assistedFor(postId, platform.name)),
          ),
        ActivityItem(
          kind: ActivityKind.published ||
              ActivityKind.failed ||
              ActivityKind.assistedConfirmed,
          :final postId?,
        ) =>
          () => unawaited(context.push(RoutePaths.libraryPostFor(postId))),
        _ => null,
      };

  Future<void> _retry(BuildContext context, ActivityItem item) async {
    final cubit = context.read<ActivityCubit>();
    final account = state.accountToReconnect(item);
    if (account == null) {
      await cubit.retryTapped(item);
      return;
    }
    final shouldReconnect = await showReconnectDialog(
      context: context,
      account: account,
    );
    if (shouldReconnect) await cubit.reconnectAndRetryTapped(item);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    final now = context.read<Clock>().now();
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        for (final group in state.groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              AppSpacing.md,
              AppSpacing.screenMargin,
              AppSpacing.xxs,
            ),
            child: Semantics(
              header: true,
              child: Text(switch (group.day) {
                ActivityDay.today => l10n.activityToday,
                ActivityDay.yesterday => l10n.activityYesterday,
                ActivityDay.earlier => l10n.activityEarlier,
              }, style: styles.small.copyWith(color: colors.sub)),
            ),
          ),
          // B3 draws its rows 68 dp apart: a 64 dp row and this gap.
          for (final item in group.items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: ActivityRow(
                item: item,
                now: now,
                showsDate: group.day == ActivityDay.earlier,
                failureReason: state.failureReasonOf(item),
                onRetry: state.canRetry(item) && !state.isRetrying(item)
                    ? () => _retry(context, item)
                    : null,
                onTap: _opening(context, item),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.xl,
            AppSpacing.screenMargin,
            0,
          ),
          child: Text(
            l10n.activityKeptFor(activityRetention.inDays),
            style: styles.small.copyWith(color: colors.sub),
          ),
        ),
      ],
    );
  }
}
