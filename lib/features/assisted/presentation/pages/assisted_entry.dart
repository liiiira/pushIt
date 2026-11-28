import 'package:equatable/equatable.dart';

/// How G2 was opened: from the G1 notification, the caption is already
/// copied (and with "Open {platform}", the platform already opened).
///
/// Passed as the route's `extra`.
final class AssistedEntry extends Equatable {
  const new({this.isCaptionCopied = false, this.isAppOpened = false});

  final bool isCaptionCopied;
  final bool isAppOpened;

  @override
  List<Object?> get props => [isCaptionCopied, isAppOpened];
}
