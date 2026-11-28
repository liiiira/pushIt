import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_segmented_control.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/presentation/cubit/plans_cubit.dart';
import 'package:pushit/features/plans/presentation/widgets/plan_option_card.dart';

/// H2: Monthly or Yearly, then Free, Pro and Studio.
class PlansView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<PlansCubit>();
    return BlocListener<PlansCubit, PlansState>(
      listenWhen: (previous, current) =>
          (current.purchased != null &&
              previous.purchased != current.purchased) ||
          (current.actionFailure != null &&
              previous.actionFailure != current.actionFailure),
      listener: (context, state) {
        final purchased = state.purchased;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              state.actionFailure != null || purchased == null
                  ? l10n.plansPurchaseFailed
                  : l10n.plansPurchased(l10n.planName(purchased)),
            ),
          ),
        );
      },
      child: Scaffold(
        backgroundColor: context.colors.bg,
        appBar: AppTopBar(title: l10n.plansTitle),
        body: BlocBuilder<PlansCubit, PlansState>(
          builder: (context, state) => switch (state.status) {
            ViewStatus.failure => ErrorStateView(onRetry: cubit.reloadTapped),
            ViewStatus.ready => _Plans(state: state),
            _ => const SkeletonList(),
          },
        ),
      ),
    );
  }
}

class _Plans extends StatelessWidget {
  const new({required this.state});

  final PlansState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<PlansCubit>();
    final currentIndex = state.plans.indexWhere(
      (plan) => plan.tier == state.current,
    );
    PlanOffer offerOf(int index) {
      if (index == currentIndex) return PlanOffer.current;
      if (index < currentIndex) return PlanOffer.none;
      return index == currentIndex + 1
          ? PlanOffer.recommended
          : PlanOffer.other;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        AppSpacing.md,
        AppSpacing.screenMargin,
        AppSpacing.xl,
      ),
      children: [
        AppSegmentedControl<BillingPeriod>(
          segments: [
            AppSegment(value: BillingPeriod.monthly, label: l10n.plansMonthly),
            AppSegment(value: BillingPeriod.yearly, label: l10n.plansYearly),
          ],
          selected: state.period,
          onChanged: cubit.periodChanged,
        ),
        for (final (index, plan) in state.plans.indexed) ...[
          const SizedBox(height: AppSpacing.sm),
          PlanOptionCard(
            plan: plan,
            period: state.period,
            offer: offerOf(index),
            onChoose: state.buying == null
                ? () => cubit.chooseTapped(plan.tier)
                : null,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Text(
          l10n.plansFooter,
          style: context.textStyles.small.copyWith(color: context.colors.sub),
        ),
      ],
    );
  }
}
