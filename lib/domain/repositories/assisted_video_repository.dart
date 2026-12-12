/// The phone's own copy of each video it uploaded, so assisted posting (G2)
/// can hand the video to the platform's app without downloading it again.
/// Every method is best effort: a copy that is missing only means the
/// creator picks the video from their gallery, as before.
abstract interface class AssistedVideoRepository {
  /// Keeps a copy of [filePath], the picked video, as [videoId].
  Future<void> keep(String videoId, String filePath);

  /// Whether this phone has a copy of [videoId].
  Future<bool> has(String videoId);

  /// Deletes the copies of videos not in [videoIds], once a day old: a video
  /// still being composed is no post yet.
  Future<void> keepOnly(Set<String> videoIds);

  /// Deletes every copy: when nobody is signed in.
  Future<void> clear();
}
