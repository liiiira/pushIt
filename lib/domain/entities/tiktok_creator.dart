import 'package:equatable/equatable.dart';
import 'package:pushit/domain/enums/tiktok_privacy.dart';

/// What a TikTok account may post now, read from TikTok before D7: TikTok
/// asks that the creator chooses only among these.
final class TikTokCreator extends Equatable {
  const new({
    required this.username,
    required this.nickname,
    required this.privacyOptions,
    required this.maxDuration,
    this.commentsOff = false,
    this.duetOff = false,
    this.stitchOff = false,
  });

  final String username;
  final String nickname;

  /// The privacy choices the account offers; only "Only me" until TikTok
  /// audits pushIt.
  final List<TikTokPrivacy> privacyOptions;

  /// The account's own longest video; `null` when TikTok names none.
  final Duration? maxDuration;

  /// Turned off in the creator's TikTok settings: D7 greys them out.
  final bool commentsOff;
  final bool duetOff;
  final bool stitchOff;

  @override
  List<Object?> get props => [
    username,
    nickname,
    privacyOptions,
    maxDuration,
    commentsOff,
    duetOff,
    stitchOff,
  ];
}
