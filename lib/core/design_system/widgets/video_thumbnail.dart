import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_radii.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/formatters.dart';
import 'package:pushit/core/images/kept_frame_image.dart';
import 'package:pushit/domain/domain.dart';

/// The picture of [frame], from its link and kept on the phone for offline;
/// null without a frame.
ImageProvider? frameImage(VideoFrame? frame) =>
    frame == null ? null : KeptFrameImage(frame.url);

/// A 9:16 video in `block`, with an optional frame of it ([image]),
/// duration, play icon and selection ring. The block shows while the frame
/// loads, when it fails, and when the video has none (the fake scenarios).
///
/// Fills the width it is given, or [width] when set. [isSmall] uses the
/// small corner radius of list and calendar rows.
class VideoThumbnail extends StatelessWidget {
  const new({
    this.width,
    this.image,
    this.duration,
    this.hasPlayIcon = false,
    this.isSelected = false,
    this.isSmall = false,
    this.semanticLabel,
    this.onTap,
    super.key,
  });

  static const ValueKey<String> frameKey = ValueKey('video-thumbnail-frame');
  static const ValueKey<String> playKey = ValueKey('video-thumbnail-play');
  static const ValueKey<String> imageKey = ValueKey('video-thumbnail-image');

  final double? width;
  final ImageProvider? image;
  final Duration? duration;
  final bool hasPlayIcon;
  final bool isSelected;
  final bool isSmall;
  final String? semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = this.duration;
    final image = this.image;
    // On a picture, the labels sit on the accent so they stay readable.
    final onPicture = image != null;
    final labelColor = onPicture ? colors.onAccent : colors.text;
    final radius = BorderRadius.all(
      Radius.circular(isSmall ? AppRadii.thumbnailSmall : AppRadii.thumbnail),
    );
    final frame = Container(
      key: frameKey,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: colors.block, borderRadius: radius),
      foregroundDecoration: isSelected
          ? BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: colors.text,
                width: AppSizes.selectionRingWidth,
              ),
            )
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image != null)
            Image(
              key: imageKey,
              image: image,
              fit: BoxFit.cover,
              // A link signed again shows the old picture until the new one
              // is ready.
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          if (hasPlayIcon)
            Center(
              child: _OnPicture(
                isShown: onPicture,
                shape: const CircleBorder(),
                child: CustomPaint(
                  key: playKey,
                  size: const Size.square(AppSizes.icon),
                  painter: _PlayTriangle(labelColor),
                ),
              ),
            ),
          if (duration != null)
            Positioned(
              left: AppSpacing.sm,
              bottom: AppSpacing.sm,
              right: AppSpacing.xxs,
              child: Align(
                alignment: AlignmentDirectional.bottomStart,
                child: _OnPicture(
                  isShown: onPicture,
                  shape: const StadiumBorder(),
                  child: Text(
                    formatClipDuration(duration),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: context.textStyles.small.copyWith(color: labelColor),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final onTap = this.onTap;
    final content = AspectRatio(
      aspectRatio: AppSizes.videoAspectRatio,
      child: onTap == null
          ? frame
          : Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, borderRadius: radius, child: frame),
            ),
    );
    return Semantics(
      container: true,
      label: semanticLabel,
      button: onTap != null,
      selected: onTap == null ? null : isSelected,
      child: width == null ? content : SizedBox(width: width, child: content),
    );
  }
}

/// [child] on an `accent` shape when [isShown], so it reads on any picture.
class _OnPicture extends StatelessWidget {
  const new({required this.isShown, required this.shape, required this.child});

  final bool isShown;
  final ShapeBorder shape;
  final Widget child;

  @override
  Widget build(BuildContext context) => !isShown
      ? child
      : DecoratedBox(
          decoration: ShapeDecoration(
            color: context.colors.accent,
            shape: shape,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxs,
              vertical: AppSpacing.xxs / 2,
            ),
            child: child,
          ),
        );
}

/// The solid play triangle of the designs (Lucide has an outline only).
class _PlayTriangle extends CustomPainter {
  const new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.25, size.height * 0.15)
      ..lineTo(size.width * 0.85, size.height * 0.5)
      ..lineTo(size.width * 0.25, size.height * 0.85)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PlayTriangle oldDelegate) => oldDelegate.color != color;
}
