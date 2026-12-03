import 'package:equatable/equatable.dart';
import 'package:pushit/domain/domain.dart';

/// A push from the server (docs/API.md §4.4, Push): the activity item it
/// announces. The app writes its text; the server sends only these fields.
final class PushMessage extends Equatable {
  const new({
    required this.kind,
    this.postId,
    this.postTitle,
    this.platform,
    this.platformCount,
  });

  final ActivityKind kind;
  final String? postId;
  final String? postTitle;
  final PlatformId? platform;
  final int? platformCount;

  @override
  List<Object?> get props => [kind, postId, postTitle, platform, platformCount];
}

/// A push's data (FCM data values are strings), or `null` for one this
/// version of the app does not know.
PushMessage? pushMessageFromData(Map<String, Object?> data) {
  final kind = ActivityKind.values.asNameMap()[data['kind']];
  final platformName = data['platform'];
  final platform = PlatformId.values.asNameMap()[platformName];
  if (kind == null || (platformName != null && platform == null)) return null;
  final count = data['platform_count'];
  return PushMessage(
    kind: kind,
    postId: data['post_id'] as String?,
    postTitle: data['post_title'] as String?,
    platform: platform,
    platformCount: count is String ? int.tryParse(count) : null,
  );
}

/// Firebase Cloud Messaging on the device. `PushCoordinator` registers the
/// token and acts on the messages.
abstract interface class PushMessages {
  /// This device's token, or `null` while push is unavailable.
  Future<String?> token();

  /// A new token for this device.
  Stream<String> get tokenChanges;

  /// Every push while the app runs.
  Stream<PushMessage> get received;

  /// A tap on a push's notification while the app runs.
  Stream<PushMessage> get opened;

  /// The tap that launched the app, if any.
  Future<PushMessage?> launchMessage();
}

/// Until a Firebase project exists (docs/PLAN.md, Phase 3): no token, no
/// message. Everything else about push works without it.
final class PushUnavailable implements PushMessages {
  const new();

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenChanges => const Stream.empty();

  @override
  Stream<PushMessage> get received => const Stream.empty();

  @override
  Stream<PushMessage> get opened => const Stream.empty();

  @override
  Future<PushMessage?> launchMessage() async => null;
}
