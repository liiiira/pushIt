import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/secondary_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/l10n/price_labels.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/domain/plan_highlights.dart';

/// How a plan card offers its plan.
enum PlanOffer {
  /// The plan the user is on.
  current,

  /// The next plan up: a primary Choose button.
  recommended,

  /// Another plan up: a secondary Choose button.
  other,

  /// A plan below the current one: cancelled in Google Play instead.
  none,
}

/// One plan on H2: name, price for the period, highlights, then Choose or
/// "Your current plan".
class PlanOptionCard extends StatelessWidget {
  const new({
    required this.plan,
    required this.period,
    required this.offer,
    required this.onChoose,
    super.key,
  });

  final Plan plan;
  final BillingPeriod period;
  final PlanOffer offer;

  /// Null while a purchase runs.
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    final name = l10n.planName(plan.tier);
    final isFree = plan.monthlyPriceUsd == 0;
    final price = switch (period) {
      BillingPeriod.monthly => plan.monthlyPriceUsd,
      BillingPeriod.yearly => plan.yearlyPriceUsd,
    };
    final choose = l10n.plansChoose(name);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: styles.title.copyWith(color: colors.text),
                ),
              ),
              Text(
                context.usdLabel(price),
                style: styles.title.copyWith(color: colors.text),
              ),
              if (!isFree) ...[
                const SizedBox(width: AppSpacing.xxs),
                Text(switch (period) {
                  BillingPeriod.monthly => l10n.plansPerMonth,
                  BillingPeriod.yearly => l10n.plansPerYear,
                }, style: styles.small.copyWith(color: colors.sub)),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final highlight in planHighlights(plan))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.check,
                    size: AppSizes.iconSmall,
                    color: colors.text,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      _highlightText(l10n, highlight),
                      style: styles.body.copyWith(color: colors.text),
                    ),
                  ),
                ],
              ),
            ),
          switch (offer) {
            PlanOffer.current => Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                l10n.plansCurrent,
                style: styles.small.copyWith(color: colors.sub),
              ),
            ),
            PlanOffer.recommended => Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: PrimaryButton(
                label: choose,
                size: AppButtonSize.small,
                onPressed: onChoose,
              ),
            ),
            PlanOffer.other => Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: SecondaryButton(
                label: choose,
                size: AppButtonSize.small,
                onPressed: onChoose,
              ),
            ),
            PlanOffer.none => const SizedBox.shrink(),
          },
        ],
      ),
    );
  }

  String _highlightText(AppLocalizations l10n, PlanHighlight highlight) {
    final count = highlight.count ?? 0;
    return switch (highlight.kind) {
      PlanHighlightKind.connectedAccounts =>
        l10n.plansHighlightConnectedAccounts(count),
      PlanHighlightKind.monthlyVideos => l10n.plansHighlightMonthlyVideos(
        count,
      ),
      PlanHighlightKind.unlimitedPosts => l10n.plansHighlightUnlimited,
      PlanHighlightKind.upToAccounts => l10n.plansHighlightUpToAccounts(count),
      PlanHighlightKind.statistics => l10n.plansHighlightStatistics,
      PlanHighlightKind.publishingToX => l10n.plansHighlightX,
      PlanHighlightKind.severalBrands => l10n.plansHighlightBrands,
    };
  }
}
