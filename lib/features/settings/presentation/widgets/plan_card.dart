import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_progress_bar.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/plans.dart';

/// H1: the plan, See plans, and how much of it is used.
class PlanCard extends StatelessWidget {
  const new({required this.plan, required this.usage, super.key});

  final Plan plan;

  /// `null` until known: the bar and its line wait.
  final UsageSummary? usage;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final usage = this.usage;
    final videoLimit = usage?.videoLimit;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.settingsPlanName(l10n.planName(plan.tier)),
                  style: context.textStyles.bodyStrong.copyWith(
                    color: colors.text,
                  ),
                ),
              ),
              PrimaryButton(
                label: l10n.settingsSeePlans,
                size: AppButtonSize.small,
                onPressed: () => context.push(RoutePaths.plans),
              ),
            ],
          ),
          if (usage != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppProgressBar(value: usage.progress),
            const SizedBox(height: AppSpacing.xs),
            Text(
              videoLimit == null
                  ? l10n.settingsUsageUnlimited(
                      usage.accountsUsed,
                      usage.accountLimit,
                    )
                  : l10n.settingsUsageLimited(
                      usage.videosUsed,
                      videoLimit,
                      usage.accountsUsed,
                      usage.accountLimit,
                    ),
              style: context.textStyles.small.copyWith(color: colors.sub),
            ),
          ],
        ],
      ),
    );
  }
}
