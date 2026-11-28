import 'package:equatable/equatable.dart';
import 'package:pushit/domain/domain.dart';

enum PlanHighlightKind {
  connectedAccounts,
  monthlyVideos,
  unlimitedPosts,
  upToAccounts,
  statistics,
  publishingToX,
  severalBrands,
}

/// One line of a plan card (H2), with its number when it has one.
final class PlanHighlight extends Equatable {
  const new(this.kind, [this.count]);

  final PlanHighlightKind kind;
  final int? count;

  @override
  List<Object?> get props => [kind, count];
}

/// What H2 lists for [plan]: Free's limits, then what each paid plan adds
/// over the one below it.
List<PlanHighlight> planHighlights(Plan plan) {
  final postLimit = plan.monthlyPostLimit;
  return switch (plan.tier) {
    PlanTier.free => [
      PlanHighlight(PlanHighlightKind.connectedAccounts, plan.accountLimit),
      if (postLimit != null)
        PlanHighlight(PlanHighlightKind.monthlyVideos, postLimit),
    ],
    PlanTier.pro => [
      if (postLimit == null)
        const PlanHighlight(PlanHighlightKind.unlimitedPosts),
      PlanHighlight(PlanHighlightKind.upToAccounts, plan.accountLimit),
      if (plan.hasStatistics) const PlanHighlight(PlanHighlightKind.statistics),
      if (plan.hasX) const PlanHighlight(PlanHighlightKind.publishingToX),
    ],
    PlanTier.studio => [
      PlanHighlight(PlanHighlightKind.upToAccounts, plan.accountLimit),
      const PlanHighlight(PlanHighlightKind.severalBrands),
    ],
  };
}
