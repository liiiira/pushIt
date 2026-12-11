import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

VideoFrame _frame(int seconds) => VideoFrame(
  at: Duration(seconds: seconds),
  url: 'https://f/$seconds.jpg',
);

VideoAsset _video(List<VideoFrame> frames) => VideoAsset(
  id: 'v',
  fileName: 'v.mp4',
  duration: const Duration(seconds: 8),
  sizeBytes: 1,
  width: 1080,
  height: 1920,
  frames: frames,
);

void main() {
  group('VideoAsset', () {
    test('has no frames unless the server cut them', () {
      const video = VideoAsset(
        id: 'v',
        fileName: 'v.mp4',
        duration: Duration(seconds: 8),
        sizeBytes: 1,
        width: 1080,
        height: 1920,
      );

      expect(video.frames, isEmpty);
      expect(video.frameAt(Duration.zero), isNull);
    });

    test('frames are part of its value and can be copied', () {
      final video = _video([_frame(0)]);

      expect(video, _video([_frame(0)]));
      expect(video, isNot(_video([_frame(1)])));
      expect(video.copyWith(frames: [_frame(2)]).frames, [_frame(2)]);
      expect(video.copyWith(fileName: 'w.mp4').frames, [_frame(0)]);
    });

    group('frameAt', () {
      final video = _video([_frame(0), _frame(1), _frame(2), _frame(4)]);

      test('gives the frame at that time', () {
        expect(video.frameAt(const Duration(seconds: 2)), _frame(2));
      });

      test('else the last one before it', () {
        expect(video.frameAt(const Duration(seconds: 3)), _frame(2));
        expect(video.frameAt(const Duration(seconds: 7)), _frame(4));
      });

      test('else the first one', () {
        final late = _video([_frame(1), _frame(2)]);

        expect(late.frameAt(Duration.zero), _frame(1));
      });
    });
  });
}
