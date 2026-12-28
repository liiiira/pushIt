import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

ConnectedAccount _account(PlatformId platform, AccountMode mode) =>
    ConnectedAccount(
      id: 'acc-${platform.name}',
      platform: platform,
      handle: '@me',
      label: 'Me',
      accountType: 'creator',
      mode: mode,
      health: AccountHealth.connected,
    );

final List<ConnectedAccount> _signedIn = [
  _account(PlatformId.instagram, AccountMode.automatic),
];
final List<ConnectedAccount> _notSignedIn = [
  _account(PlatformId.instagram, AccountMode.assisted),
];

void main() {
  group('isAssistedOn', () {
    test("follows the account's mode", () {
      expect(isAssistedOn(PlatformId.instagram, _notSignedIn), isTrue);
      expect(isAssistedOn(PlatformId.instagram, _signedIn), isFalse);
    });

    test("without an account, the platform's own method", () {
      // Every platform posts by itself today; TikTok did not until 0.4.
      for (final platform in PlatformId.values) {
        expect(isAssistedOn(platform, const []), isFalse, reason: '$platform');
      }
    });
  });

  group('deleteMethodOn', () {
    test('what the creator posts themselves, they delete themselves', () {
      expect(
        deleteMethodOn(PlatformId.instagram, _notSignedIn),
        DeleteMethod.assisted,
      );
      expect(
        deleteMethodOn(PlatformId.instagram, _signedIn),
        DeleteMethod.automatic,
      );
    });

    test('a platform that cannot delete never does', () {
      expect(
        deleteMethodOn(PlatformId.tiktok, [
          _account(PlatformId.tiktok, AccountMode.automatic),
        ]),
        DeleteMethod.assisted,
      );
    });

    test("without an account, the platform's own method", () {
      expect(
        deleteMethodOn(PlatformId.instagram, const []),
        DeleteMethod.automatic,
      );
    });

    test('TikTok deletes are assisted although pushIt posts there', () {
      expect(
        deleteMethodOn(PlatformId.tiktok, const []),
        DeleteMethod.assisted,
      );
    });
  });

  group('deleteMethodOf', () {
    PostTarget target(
      TargetStatus status, {
      PlatformId platform = PlatformId.instagram,
      String? accountId = 'acc',
      bool hasLink = false,
    }) => PostTarget(
      platform: platform,
      status: status,
      accountId: accountId,
      url: hasLink ? Uri.parse('https://example.com/p') : null,
    );

    test('nothing posted yet: pushIt only takes it off the post', () {
      for (final status in [
        TargetStatus.scheduled,
        TargetStatus.awaitingUser,
        TargetStatus.failed,
      ]) {
        expect(
          deleteMethodOf(target(status), _notSignedIn),
          DeleteMethod.automatic,
          reason: status.name,
        );
      }
    });

    test('posted by the creator: they delete it, whatever the account now', () {
      expect(
        deleteMethodOf(target(TargetStatus.published), _signedIn),
        DeleteMethod.assisted,
      );
    });

    test('posted by pushIt: as the account allows now', () {
      final posted = target(TargetStatus.published, hasLink: true);
      expect(deleteMethodOf(posted, _signedIn), DeleteMethod.automatic);
      expect(deleteMethodOf(posted, _notSignedIn), DeleteMethod.assisted);
    });

    test('still on its way: as the account allows now', () {
      for (final status in [TargetStatus.uploading, TargetStatus.processing]) {
        expect(
          deleteMethodOf(target(status), _signedIn),
          DeleteMethod.automatic,
          reason: status.name,
        );
      }
    });

    test('its account disconnected since: the creator deletes it', () {
      expect(
        deleteMethodOf(
          target(TargetStatus.published, accountId: null, hasLink: true),
          // Connected again, but not the account that posted it.
          _signedIn,
        ),
        DeleteMethod.assisted,
      );
    });

    test('a platform that cannot delete never does', () {
      expect(
        deleteMethodOf(
          target(
            TargetStatus.published,
            platform: PlatformId.tiktok,
            hasLink: true,
          ),
          [_account(PlatformId.tiktok, AccountMode.automatic)],
        ),
        DeleteMethod.assisted,
      );
    });
  });
}
