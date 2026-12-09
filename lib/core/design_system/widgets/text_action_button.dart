import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_colors.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_button_label.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_button_style.dart';

/// A label-only action in `text` colour, e.g. "Disconnect" (full) or an
/// underlined "Fix" / "Forgot password?" (small).
///
/// Small text actions have no side padding, so they line up with the text
/// around them; the tap target still grows to 48 dp.
///
/// Disabled, the label turns `sub`, unless [isDimmedWhenDisabled] is false:
/// a countdown the action waits on stays in `text` (A7: "Send again in
/// 0:42").
class TextActionButton extends StatelessWidget {
  const new({
    required this.label,
    required this.onPressed,
    this.size = AppButtonSize.full,
    this.isUnderlined = false,
    this.isDimmedWhenDisabled = true,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonSize size;
  final bool isUnderlined;
  final bool isDimmedWhenDisabled;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TextButton(
      onPressed: onPressed,
      style: appButtonStyle(
        size: size,
        styles: context.textStyles,
        background: AppColors.transparent,
        foreground: colors.text,
        disabledBackground: AppColors.transparent,
        disabledForeground: isDimmedWhenDisabled ? colors.sub : colors.text,
        horizontalPadding: switch (size) {
          AppButtonSize.full => AppSpacing.lg,
          AppButtonSize.small => 0,
        },
        decoration: isUnderlined
            ? TextDecoration.underline
            : TextDecoration.none,
      ),
      child: AppButtonLabel(label: label, icon: icon),
    );
  }
}
