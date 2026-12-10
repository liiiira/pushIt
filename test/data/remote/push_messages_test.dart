import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/data/remote/push_messages.dart';
import 'package:pushit/domain/domain.dart';

void main() {
  test('a push carries the activity item it announces, as strings', () {
    expect(
      pushMessageFromData({
        'kind': 'published',
        'post_id': 'p1',
        'post_title': 'Morning',
        'platform_count': '3',
      }),
      const PushMessage(
        kind: ActivityKind.published,
        postId: 'p1',
        postTitle: 'Morning',
        platformCount: 3,
      ),
    );
    expect(
      pushMessageFromData({'kind': 'reconnectNeeded', 'platform': 'youtube'}),
      const PushMessage(
        kind: ActivityKind.reconnectNeeded,
        platform: PlatformId.youtube,
      ),
    );
  });

  test('a push this version does not know is ignored', () {
    expect(pushMessageFromData({'kind': 'weeklyPlan'}), isNull);
    expect(
      pushMessageFromData({'kind': 'failed', 'platform': 'myspace'}),
      isNull,
    );
    expect(pushMessageFromData({}), isNull);
  });

  test('without Firebase there is no token and no message', () async {
    const unavailable = PushUnavailable();

    expect(await unavailable.token(), isNull);
    expect(await unavailable.launchMessage(), isNull);
    expect(await unavailable.received.isEmpty, isTrue);
    expect(await unavailable.opened.isEmpty, isTrue);
    expect(await unavailable.tokenChanges.isEmpty, isTrue);
  });

  test('a push travels in a notification payload and comes back whole', () {
    const data = {'kind': 'failed', 'post_id': 'p1', 'platform': 'tiktok'};

    final payload = pushPayloadOf(data);

    expect(payload, startsWith('push:'));
    expect(
      pushMessageFromPayload(payload),
      const PushMessage(
        kind: ActivityKind.failed,
        postId: 'p1',
        platform: PlatformId.tiktok,
      ),
    );
  });

  test('a payload that is not a push is not one', () {
    expect(pushMessageFromPayload(null), isNull);
    expect(pushMessageFromPayload('post-1|tiktok'), isNull);
    expect(pushMessageFromPayload('push:not json'), isNull);
  });
}
