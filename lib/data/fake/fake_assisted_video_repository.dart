import 'package:pushit/domain/domain.dart';
import 'package:url_launcher/url_launcher.dart';

/// The phone's copies of videos, in memory. Fake data uploads nothing, so it
/// starts with none, and assisted posting asks the creator to pick the video
/// from their gallery.
final class FakeAssistedVideoRepository implements AssistedVideoRepository {
  final Set<String> _kept = {};

  /// Opens the platform's home, as the app did before the hand-off.
  @override
  Future<OpenedWith> open(
    PlatformId platform, {
    String? videoId,
    String caption = '',
  }) async {
    try {
      await launchUrl(
        platformHomeUri(platform),
        mode: LaunchMode.externalApplication,
      );
    } on Object {
      // No browser in tests; the steps stay on screen.
    }
    return OpenedWith.platformHome;
  }

  @override
  Future<void> openPage(PlatformId platform, Uri page) async {
    try {
      await launchUrl(page, mode: LaunchMode.externalApplication);
    } on Object {
      // No browser in tests; the steps stay on screen.
    }
  }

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
