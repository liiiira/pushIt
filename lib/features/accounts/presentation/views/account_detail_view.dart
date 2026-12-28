import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_dialog.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/bottom_action_bar.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/platform_logo.dart';
import 'package:pushit/core/design_system/widgets/secondary_button.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/design_system/widgets/text_action_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/domain/account_display.dart';
import 'package:pushit/features/accounts/presentation/cubit/account_detail_cubit.dart';
import 'package:pushit/features/accounts/presentation/widgets/reconnect_dialog.dart';

/// C4: mode, health, sign-in expiry, delete method and statistics, with
/// Reconnect and Disconnect pinned at the bottom.
class AccountDetailView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocListener<AccountDetailCubit, AccountDetailState>(
      listenWhen: (previous, current) =>
          (current.isDisconnected && !previous.isDisconnected) ||
          (current.actionFailure != null &&
              previous.actionFailure != current.actionFailure),
      listener: (context, state) {
        if (state.isDisconnected) return context.pop();
        final message = switch (state.failedAction) {
          AccountAction.reconnect => l10n.commonReconnectFailed,
          AccountAction.disconnect || null => l10n.accountsDisconnectFailed,
        };
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      },
      child: BlocBuilder<AccountDetailCubit, AccountDetailState>(
        builder: (context, state) {
          final account = state.account;
          return Scaffold(
            backgroundColor: context.colors.bg,
            appBar: AppTopBar(
              title: account == null ? '' : l10n.platformName(account.platform),
            ),
            body: switch (state.status) {
              ViewStatus.failure => ErrorStateView(
                onRetry: context.read<AccountDetailCubit>().reloadTapped,
              ),
              ViewStatus.ready when account != null => _Detail(
                account: account,
              ),
              ViewStatus.empty || ViewStatus.ready => EmptyStateView(
                icon: LucideIcons.user,
                title: l10n.accountsDetailGone,
              ),
              ViewStatus.initial || ViewStatus.loading => const SkeletonList(),
            },
          );
        },
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const new({required this.account});

  final ConnectedAccount account;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    final cubit = context.read<AccountDetailCubit>();
    final platform = l10n.platformName(account.platform);
    // An assisted account may have no name: the platform's stands in.
    final displayName = accountDisplayName(account);
    final name = displayName.isEmpty ? platform : displayName;
    final daysLeft = signInDaysLeft(account, now: context.read<Clock>().now());
    String modeName(AccountMode mode) => switch (mode) {
      AccountMode.automatic => l10n.accountsModeAutomatic,
      AccountMode.assisted => l10n.accountsModeAssisted,
    };
    final rows = {
      l10n.accountsDetailMode: modeName(account.mode),
      l10n.accountsDetailHealth: switch (account.health) {
        AccountHealth.connected => l10n.accountsConnected,
        AccountHealth.expiringSoon => l10n.accountsExpiresSoon,
        AccountHealth.expired => l10n.accountsSessionExpired,
      },
      l10n.accountsDetailExpires: switch (daysLeft) {
        null when account.mode == AccountMode.assisted =>
          l10n.accountsDetailNoSignIn,
        null => l10n.accountsDetailUnknown,
        0 => l10n.accountsDetailExpired,
        final days => l10n.accountsDetailDaysLeft(days),
      },
      l10n.accountsDetailDelete: switch (deleteMethodOn(account.platform, [
        account,
      ])) {
        DeleteMethod.automatic => l10n.accountsModeAutomatic,
        DeleteMethod.assisted => l10n.accountsModeAssisted,
      },
      l10n.accountsDetailStatistics: switch (account.mode) {
        AccountMode.assisted => l10n.accountsStatsNotYet,
        AccountMode.automatic when !givesNumbers(account.platform) =>
          l10n.accountsStatsNone(platform),
        AccountMode.automatic => l10n.accountsStatsAvailable,
      },
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              AppSpacing.xs,
              AppSpacing.screenMargin,
              AppSpacing.xl,
            ),
            children: [
              Row(
                children: [
                  PlatformLogo(platform: account.platform),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: styles.title.copyWith(color: colors.text),
                        ),
                        Text(
                          _typeName(l10n),
                          style: styles.small.copyWith(color: colors.sub),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  children: [
                    for (final MapEntry(key: label, :value) in rows.entries)
                      AppListRow(
                        title: label,
                        value: value,
                        isTitleMuted: true,
                      ),
                  ],
                ),
              ),
              if (account.platform == PlatformId.tiktok &&
                  account.mode == AccountMode.automatic) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  l10n.accountsDetailTikTokPrivate,
                  style: styles.small.copyWith(color: colors.sub),
                ),
              ],
            ],
          ),
        ),
        BottomActionBar(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SecondaryButton(
                label: l10n.accountsReconnectPrimary,
                onPressed: () async {
                  final state = cubit.state;
                  final shouldReconnect =
                      !canReconnect(account) ||
                      await showReconnectDialog(
                        context: context,
                        account: account,
                        risk: state.risk,
                      );
                  if (shouldReconnect) await cubit.reconnectTapped();
                },
              ),
              const SizedBox(height: AppSpacing.xxs),
              TextActionButton(
                label: l10n.accountsDisconnect,
                onPressed: () async {
                  final shouldDisconnect = await showAppDialog<bool>(
                    context: context,
                    title: l10n.accountsDisconnectTitle(platform),
                    message: l10n.accountsDisconnectMessage(name),
                    actions: [
                      AppDialogAction(
                        label: l10n.accountsDisconnect,
                        value: true,
                      ),
                      AppDialogAction(
                        label: l10n.accountsDisconnectKeep,
                        value: false,
                        kind: AppDialogActionKind.text,
                      ),
                    ],
                  );
                  if (shouldDisconnect ?? false) {
                    await cubit.disconnectTapped();
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _typeName(AppLocalizations l10n) => switch (account.accountType) {
    'channel' => l10n.accountsTypeChannel,
    'creator' => l10n.accountsTypeCreator,
    'page' => l10n.accountsTypePage,
    'personal' => l10n.accountsTypePersonal,
    'business' => l10n.accountsTypeBusiness,
    _ => l10n.accountsTypeOther,
  };
}
