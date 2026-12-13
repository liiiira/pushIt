import 'package:equatable/equatable.dart';
import 'package:pushit/domain/enums/platform_id.dart';

/// A per-platform text override (D5).
///
/// [title] is only read from posts saved before 0.3.6, when YouTube's title
/// lived here; the post's own title (`PostDraft.title`, `Post.givenTitle`)
/// replaced it, and new copies carry none.
final class PlatformCopy extends Equatable {
  const new({required this.platform, required this.text, this.title});

  final PlatformId platform;
  final String? title;
  final String text;

  PlatformCopy copyWith({
    PlatformId? platform,
    String? Function()? title,
    String? text,
  }) => PlatformCopy(
    platform: platform ?? this.platform,
    title: title != null ? title() : this.title,
    text: text ?? this.text,
  );

  @override
  List<Object?> get props => [platform, title, text];
}
