import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/secondary_button.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/features/accounts/presentation/cubit/accounts_cubit.dart';
import 'package:pushit/features/accounts/presentation/widgets/account_row.dart';
import 'package:pushit/features/accounts/presentation/widgets/reconnect_dialog.dart';

/// C1, with the empty, loading (I2) and error (I3) states.
class AccountsView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return BlocListener<AccountsCubit, AccountsState>(
      listenWhen: (previous, current) =>
          current.actionFailure != null &&
          previous.actionFailure != current.actionFailure,
      listener: (context, state) => ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.accountsReconnectFailed))),
      child: Scaffold(
        backgroundColor: colors.bg,
        body: SafeArea(
          bottom: false,
          child: BlocBuilder<AccountsCubit, AccountsState>(
            builder: (context, state) {
              final limit = state.accountLimit;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.screenMargin,
                      AppSpacing.xl,
                      AppSpacing.screenMargin,
                      AppSpacing.md,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              l10n.accountsTitle,
                              style: context.textStyles.h1.copyWith(
                                color: colors.text,
                              ),
                            ),
                          ),
                        ),
                        if (limit != null && state.status == ViewStatus.ready)
                          Text(
                            l10n.accountsCount(state.accounts.length, limit),
                            style: context.textStyles.small.copyWith(
                              color: colors.sub,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: switch (state.status) {
                      ViewStatus.failure => ErrorStateView(
                        onRetry: context.read<AccountsCubit>().reloadTapped,
                      ),
                      ViewStatus.empty => EmptyStateView(
                        icon: LucideIcons.user,
                        title: l10n.accountsEmptyTitle,
                        message: l10n.accountsEmptyMessage,
                        actionLabel: l10n.accountsAdd,
                        onAction: () => context.push(RoutePaths.addAccount),
                      ),
                      ViewStatus.ready => _AccountList(state: state),
                      ViewStatus.initial ||
                      ViewStatus.loading => const SkeletonList(),
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AccountList extends StatelessWidget {
  const new({required this.state});

  final AccountsState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<AccountsCubit>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        0,
        AppSpacing.screenMargin,
        AppSpacing.xl,
      ),
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            children: [
              for (final account in state.accounts)
                AccountRow(
                  account: account,
                  onTap: () =>
                      context.push(RoutePaths.accountDetailFor(account.id)),
                  onReconnect: () async {
                    final shouldReconnect = await showReconnectDialog(
                      context: context,
                      account: account,
                      risk: state.riskOf(account),
                    );
                    if (shouldReconnect) await cubit.reconnectTapped(account);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SecondaryButton(
            label: l10n.accountsAdd,
            size: AppButtonSize.small,
            onPressed: () => context.push(RoutePaths.addAccount),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          l10n.accountsModesExplained,
          style: context.textStyles.small.copyWith(color: context.colors.sub),
        ),
      ],
    );
  }
}
