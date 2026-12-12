import 'package:pushit/domain/domain.dart';

/// The phone's copies of videos, in memory. Fake data uploads nothing, so it
/// starts with none, and assisted posting asks the creator to pick the video
/// from their gallery.
final class FakeAssistedVideoRepository implements AssistedVideoRepository {
  final Set<String> _kept = {};

  @override
  Future<void> keep(String videoId, String filePath) async =>
      _kept.add(videoId);

  @override
  Future<bool> has(String videoId) async => _kept.contains(videoId);

  @override
  Future<void> keepOnly(Set<String> videoIds) async =>
      _kept.retainAll(videoIds);

  @override
  Future<void> clear() async => _kept.clear();
}
