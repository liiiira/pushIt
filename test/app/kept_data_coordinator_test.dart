import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/kept_data_coordinator.dart';
import 'package:pushit/core/images/kept_frames.dart';
import 'package:pushit/data/fake/fixtures/fixture_posts.dart';
import 'package:pushit/domain/domain.dart';

import '../helpers/helpers.dart';

/// Records what the coordinator asks of the kept frames.
final class _Frames implements KeptFrames {
  final List<Set<String>> keptOnly = [];
  int cleared = 0;

  @override
  Future<void> keepOnly(Set<String> urls) async => keptOnly.add(urls);

  @override
  Future<void> clear() async => cleared++;
}

/// Records what the coordinator asks of the phone's copies.
final class _Videos implements AssistedVideoRepository {
  final List<Set<String>> keptOnly = [];
  int cleared = 0;

  @override
  Future<OpenedWith> open(
    PlatformId platform, {
    String? videoId,
    String caption = '',
  }) async => OpenedWith.platformHome;

  @override
  Future<void> openPage(PlatformId platform, Uri page) async {}

  @override
  Future<void> keep(String videoId, String filePath) async {}

  @override
  Future<bool> has(String videoId) async => false;

  @override
  Future<void> keepOnly(Set<String> videoIds) async => keptOnly.add(videoIds);

  @override
  Future<void> clear() async => cleared++;
}

const _sara = User(
  id: 'u1',
  name: 'Sara',
  email: 'sara@example.com',
  isEmailVerified: true,
);

void main() {
  late _Videos videos;
  late _Frames frames;
  late StreamController<List<Post>> posts;
  late StreamController<User?> users;
  late KeptDataCoordinator coordinator;

  setUp(() {
    videos = _Videos();
    frames = _Frames();
    posts = StreamController.broadcast();
    users = StreamController.broadcast();
    coordinator = KeptDataCoordinator(
      videos: videos,
      frames: frames,
      posts: () => posts.stream,
      users: users.stream,
    )..start();
  });

  tearDown(() async {
    coordinator.dispose();
    await posts.close();
    await users.close();
  });

  test('keeps only the videos the posts still need', () async {
    final all = fixturePosts(testNow);
    users.add(_sara);
    await pumpEventQueue(); // the posts are watched once someone signs in
    posts.add(all);
    await pumpEventQueue();

    expect(videos.keptOnly, [videosStillNeeded(all)]);
    expect(frames.keptOnly, [framesStillNeeded(all)]);
  });

  test('nobody signed in: every copy goes', () async {
    users.add(_sara);
    await pumpEventQueue();
    expect(videos.cleared, 0);

    users.add(null);
    await pumpEventQueue();

    expect(videos.cleared, 1);
    expect(frames.cleared, 1);
  });

  test('a failure of the posts changes nothing', () async {
    users.add(_sara);
    await pumpEventQueue();
    posts.addError(StateError('offline'));
    await pumpEventQueue();

    expect(videos.keptOnly, isEmpty);
    expect(videos.cleared, 0);
    expect(frames.keptOnly, isEmpty);
  });
}
