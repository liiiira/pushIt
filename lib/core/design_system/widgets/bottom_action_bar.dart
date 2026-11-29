import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';

/// The footer that holds a page's main actions under its scrolling body.
///
/// It keeps [child] at the screen margin, `xs` below the body and `md` above
/// the system gesture inset. Put several buttons in a `Column` with
/// `CrossAxisAlignment.stretch`.
class BottomActionBar extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenMargin,
          AppSpacing.xs,
          AppSpacing.screenMargin,
          AppSpacing.md,
        ),
        child: child,
      ),
    );
  }
}
