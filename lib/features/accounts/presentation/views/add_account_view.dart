import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/platform_logo.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/presentation/cubit/add_account_cubit.dart';
import 'package:pushit/features/accounts/presentation/widgets/connect_mode_sheet.dart';
import 'package:pushit/features/accounts/presentation/widgets/x_paid_sheet.dart';

/// The platforms in C2's order.
const List<PlatformId> _order = [
  PlatformId.youtube,
  PlatformId.instagram,
  PlatformId.facebook,
  PlatformId.tiktok,
  PlatformId.threads,
  PlatformId.linkedin,
  PlatformId.bluesky,
  PlatformId.x,
];

/// C2: every platform and what it connects. A platform opens C3 (or C6 for
/// X on plans without it); once connected, the screen closes. A platform
/// already connected says so and cannot be tapped.
class AddAccountView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return BlocListener<AddAccountCubit, AddAccountState>(
      listener: (context, state) {
        if (state.isDone) return context.pop();
        final failure = state.failure;
        if (failure == null) return;
        final plan = state.plan;
        ScaffoldMessenger.of(context).showSnackBar(
          failure is LimitReachedFailure && plan != null
              ? SnackBar(
                  content: Text(
                    l10n.accountsLimitReached(
                      l10n.planName(plan.tier),
                      plan.accountLimit,
                    ),
                  ),
                  action: SnackBarAction(
                    label: l10n.commonSeePlans,
                    onPressed: () => context.push(RoutePaths.plans),
                  ),
                )
              : SnackBar(content: Text(l10n.accountsConnectFailed)),
        );
      },
      listenWhen: (previous, current) =>
          (current.isDone && !previous.isDone) ||
          (current.failure != null && previous.failure != current.failure),
      child: Scaffold(
        backgroundColor: colors.bg,
        appBar: AppTopBar(
          title: l10n.accountsAdd,
          leading: AppTopBarLeading.close,
        ),
        body: BlocBuilder<AddAccountCubit, AddAccountState>(
          builder: (context, state) => ListView(
            padding: AppSpacing.pageBody,
            children: [
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  children: [
                    for (final platform in _order)
                      _PlatformRow(
                        platform: platform,
                        isLocked: state.isLocked(platform),
                        isConnected: state.isConnected(platform),
                        isEnabled: state.connecting == null,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                l10n.accountsAddFooter,
                style: context.textStyles.small.copyWith(color: colors.sub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlatformRow extends StatelessWidget {
  const new({
    required this.platform,
    required this.isLocked,
    required this.isConnected,
    required this.isEnabled,
  });

  final PlatformId platform;
  final bool isLocked;
  final bool isConnected;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppListRow(
      isTitleStrong: true,
      leading: PlatformLogo(
        platform: platform,
        isSelected: false,
        size: PlatformLogoSize.small,
      ),
      title: l10n.platformName(platform),
      subtitle: isLocked && !isConnected
          ? l10n.accountsPaidPlans
          : _kindOf(l10n),
      value: isConnected ? l10n.accountsConnected : null,
      hasChevron: !isLocked && !isConnected,
      trailing: switch ((isConnected, isLocked)) {
        (true, _) => Icon(
          LucideIcons.check,
          size: AppSizes.iconSmall,
          color: context.colors.text,
        ),
        (false, true) => Icon(
          LucideIcons.lock,
          size: AppSizes.iconSmall,
          color: context.colors.text,
          semanticLabel: l10n.accountsLocked,
        ),
        (false, false) => null,
      },
      onTap: isEnabled && !isConnected ? () => _open(context) : null,
    );
  }

  Future<void> _open(BuildContext context) async {
    final cubit = context.read<AddAccountCubit>();
    if (isLocked) {
      if (await showXPaidSheet(context: context) && context.mounted) {
        await context.push(RoutePaths.plans);
      }
      return;
    }
    final mode = await showConnectModeSheet(
      context: context,
      platform: platform,
    );
    if (mode != null) await cubit.connectTapped(platform, mode);
  }

  String _kindOf(AppLocalizations l10n) => switch (platform) {
    PlatformId.youtube => l10n.accountsKindYouTube,
    PlatformId.instagram => l10n.accountsKindInstagram,
    PlatformId.facebook => l10n.accountsKindFacebook,
    PlatformId.tiktok => l10n.accountsKindTikTok,
    PlatformId.threads => l10n.accountsKindThreads,
    PlatformId.linkedin => l10n.accountsKindLinkedIn,
    PlatformId.bluesky => l10n.accountsKindBluesky,
    PlatformId.x => l10n.accountsKindX,
  };
}
