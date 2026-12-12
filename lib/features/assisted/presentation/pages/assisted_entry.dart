import 'package:equatable/equatable.dart';

/// How G2 was opened: from the G1 notification, the caption is already
/// copied (and with "Open {platform}", the platform already opened).
///
/// Passed as the route's `extra`.
final class AssistedEntry extends Equatable {
  const new({
    this.isCaptionCopied = false,
    this.isAppOpened = false,
    this.isFromReminder = false,
  });

  final bool isCaptionCopied;
  final bool isAppOpened;

  /// Opened from G1, on top of whatever screen was showing: once posted,
  /// G2 shows the post instead of going back to that screen.
  final bool isFromReminder;

  @override
  List<Object?> get props => [isCaptionCopied, isAppOpened, isFromReminder];
}
