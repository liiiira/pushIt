import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_radii.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/design_system/widgets/text_action_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/invite_cubit.dart';

/// H5: the invite code, what it earned, Share invite and Copy code.
///
/// Both actions use the clipboard: sharing through the system sheet would
/// need a new dependency.
class InvitePage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        InviteCubit(referrals: context.read<ReferralRepository>())..started(),
    child: const _InviteView(),
  );
}

class _InviteView extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<InviteCubit>();
    return Scaffold(
      backgroundColor: context.colors.bg,
      appBar: AppTopBar(title: l10n.settingsInvite),
      body: BlocBuilder<InviteCubit, InviteState>(
        builder: (context, state) {
          final referral = state.referral;
          return switch (state.status) {
            ViewStatus.failure => ErrorStateView(onRetry: cubit.reloadTapped),
            ViewStatus.ready when referral != null => _Invite(
              referral: referral,
            ),
            _ => const SkeletonList(),
          };
        },
      ),
    );
  }
}

class _Invite extends StatelessWidget {
  const new({required this.referral});

  final Referral referral;

  Future<void> _copy(BuildContext context, String text, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              AppSpacing.md,
              AppSpacing.screenMargin,
              AppSpacing.xl,
            ),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  width: AppSizes.iconCircle,
                  height: AppSizes.iconCircle,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LucideIcons.gift,
                    size: AppSizes.icon,
                    color: colors.text,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Semantics(
                header: true,
                child: Text(
                  l10n.settingsInviteTitle,
                  style: styles.h1.copyWith(color: colors.text),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                l10n.settingsInviteBody,
                style: styles.body.copyWith(color: colors.sub),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                l10n.settingsInviteCode,
                style: styles.small.copyWith(color: colors.sub),
              ),
              const SizedBox(height: AppSpacing.xs),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppRadii.input),
                  ),
                ),
                child: SelectableText(
                  referral.code,
                  style: styles.body.copyWith(color: colors.text),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.settingsInviteStats(
                  referral.joinedCount,
                  referral.monthsEarned,
                ),
                style: styles.small.copyWith(color: colors.sub),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.xs,
            AppSpacing.screenMargin,
            AppSpacing.xl,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PrimaryButton(
                  label: l10n.settingsInviteShare,
                  onPressed: () => _copy(
                    context,
                    l10n.settingsInviteMessage(referral.code),
                    l10n.settingsInviteCopied,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                TextActionButton(
                  label: l10n.settingsInviteCopy,
                  onPressed: () => _copy(
                    context,
                    referral.code,
                    l10n.settingsInviteCodeCopied,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
