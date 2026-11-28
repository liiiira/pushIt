import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/domain/plan_highlights.dart';

void main() {
  test('Free: its two limits', () {
    expect(planHighlights(freePlan), const [
      PlanHighlight(PlanHighlightKind.connectedAccounts, 3),
      PlanHighlight(PlanHighlightKind.monthlyVideos, 10),
    ]);
  });

  test('Pro: what it adds over Free', () {
    expect(planHighlights(proPlan), const [
      PlanHighlight(PlanHighlightKind.unlimitedPosts),
      PlanHighlight(PlanHighlightKind.upToAccounts, 10),
      PlanHighlight(PlanHighlightKind.statistics),
      PlanHighlight(PlanHighlightKind.publishingToX),
    ]);
  });

  test('Studio: what it adds over Pro', () {
    expect(planHighlights(studioPlan), const [
      PlanHighlight(PlanHighlightKind.upToAccounts, 30),
      PlanHighlight(PlanHighlightKind.severalBrands),
    ]);
  });
}
