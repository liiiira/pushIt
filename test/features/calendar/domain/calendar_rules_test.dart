import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/fake/fixtures/fixture_accounts.dart';
import 'package:pushit/data/fake/fixtures/fixture_ids.dart';
import 'package:pushit/data/fake/fixtures/fixture_posts.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/calendar/domain/calendar_rules.dart';

final DateTime _now = DateTime(2026, 11, 12, 15, 48);
final List<Post> _posts = fixturePosts(_now);

void main() {
  test('weekFrom: the day and the six after it, across a month end', () {
    final week = weekFrom(DateTime(2026, 11, 29, 15));
    expect(week, hasLength(7));
    expect(week.first, DateTime(2026, 11, 29));
    expect(week.last, DateTime(2026, 12, 5));
  });

  test('entriesOn: the day posts in time order, without drafts', () {
    final entries = entriesOn(_posts, DateTime(2026, 11, 12));
    expect(entries.map((e) => e.post.id), [
      FixtureIds.morningBroll,
      FixtureIds.micTest,
      FixtureIds.studioTour,
      FixtureIds.behindTheDesk,
    ]);
    expect(entries.first.at, DateTime(2026, 11, 12, 9));
    expect(entriesOn(_posts, DateTime(2026, 11, 10)), isEmpty);
  });

  test('a post with several times appears at its earliest that day', () {
    final post = _posts.first.copyWith(
      targets: [
        PostTarget(
          platform: PlatformId.youtube,
          scheduledAt: DateTime(2026, 11, 13, 20),
          status: TargetStatus.scheduled,
        ),
        PostTarget(
          platform: PlatformId.tiktok,
          scheduledAt: DateTime(2026, 11, 13, 9),
          status: TargetStatus.scheduled,
        ),
      ],
    );
    expect(
      entriesOn([post], DateTime(2026, 11, 13)).single.at,
      DateTime(2026, 11, 13, 9),
    );
  });

  test('daysWithPosts: the days that have entries', () {
    expect(daysWithPosts(_posts), {
      DateTime(2026, 11, 9),
      DateTime(2026, 11, 11),
      DateTime(2026, 11, 12),
    });
  });

  group('summarizeEntry', () {
    EntrySummary summaryOf(String id, {List<ConnectedAccount>? accounts}) =>
        summarizeEntry(
          _posts.firstWhere((p) => p.id == id),
          accounts ?? fixtureAccounts(_now),
        );

    test('published, failed, scheduled and assisted', () {
      expect(
        summaryOf(FixtureIds.morningBroll),
        const EntrySummary.published(platformCount: 3),
      );
      expect(
        summaryOf(FixtureIds.micTest),
        const EntrySummary.failed(platforms: [PlatformId.tiktok]),
      );
      expect(
        summaryOf(FixtureIds.studioTour),
        const EntrySummary.scheduled(platformCount: 3),
      );
      expect(
        summaryOf(FixtureIds.behindTheDesk),
        const EntrySummary.assisted(platforms: [PlatformId.instagram]),
      );
    });

    test('signed in to Instagram, pushIt posts there', () {
      final signedIn = [
        for (final account in fixtureAccounts(_now))
          account.copyWith(mode: AccountMode.automatic),
      ];
      expect(
        summaryOf(FixtureIds.behindTheDesk, accounts: signedIn),
        const EntrySummary.scheduled(platformCount: 1),
      );
    });
  });
}
