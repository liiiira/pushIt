import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';

/// One row of a list or a card: leading, title over subtitle, then a
/// strong value, a trailing widget and a chevron, all optional.
///
/// - [isTitleMuted] shows the title in `sub`, for label and value rows
///   ("Mode … Assisted").
/// - [isTitleStrong] sets the title in `bodyStrong`, as the design does for
///   rows that name a thing (an account, a platform, a draft). Menu, switch
///   and label rows keep the regular weight.
/// - [isValueUnderlined] underlines the value, for one that asks to be
///   chosen ("Choose", D4).
/// - The value, trailing widget and chevron take at most
///   [_trailingShare] of the width; long text ellipsises instead of
///   overflowing.
/// - Tappable when [onTap] is given; always at least [AppSizes.listRow]
///   high, more than the tap target, as the design draws its rows.
/// - [padding] defaults to 16 × 12, for rows inside an `AppCard`; rows
///   straight on the screen use the screen margin instead.
class AppListRow extends StatelessWidget {
  const new({
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.trailing,
    this.hasChevron = false,
    this.isTitleMuted = false,
    this.isTitleStrong = false,
    this.isValueUnderlined = false,
    this.onTap,
    this.padding = defaultPadding,
    super.key,
  });

  static const defaultPadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.md,
    vertical: AppSpacing.sm,
  );

  static const _trailingShare = 0.6;

  final String title;
  final String? subtitle;
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final bool hasChevron;
  final bool isTitleMuted;
  final bool isTitleStrong;
  final bool isValueUnderlined;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final styles = context.textStyles;
    final leading = this.leading;
    final subtitle = this.subtitle;
    final value = this.value;
    final trailing = this.trailing;
    final hasEnd = value != null || trailing != null || hasChevron;

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSizes.listRow),
      child: Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              if (leading != null) ...[
                IconTheme.merge(
                  // Row icons are 20 dp in the design (H1's Help ring).
                  data: IconThemeData(
                    color: colors.text,
                    size: AppSizes.iconSmall,
                  ),
                  child: leading,
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: (isTitleStrong ? styles.bodyStrong : styles.body)
                          .copyWith(
                            color: isTitleMuted ? colors.sub : colors.text,
                          ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: styles.small.copyWith(color: colors.sub),
                      ),
                  ],
                ),
              ),
              if (hasEnd) ...[
                const SizedBox(width: AppSpacing.sm),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * _trailingShare,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (value != null)
                        Flexible(
                          child: Text(
                            value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: styles.bodyStrong.copyWith(
                              color: colors.text,
                              decoration: isValueUnderlined
                                  ? TextDecoration.underline
                                  : null,
                            ),
                          ),
                        ),
                      if (trailing != null) ...[
                        if (value != null) const SizedBox(width: AppSpacing.xs),
                        Flexible(child: trailing),
                      ],
                      if (hasChevron) ...[
                        if (value != null || trailing != null)
                          const SizedBox(width: AppSpacing.xxs),
                        Icon(
                          LucideIcons.chevronRight,
                          size: AppSizes.iconSmall,
                          color: colors.text,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final onTap = this.onTap;
    return MergeSemantics(
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}
