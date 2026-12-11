import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_durations.dart';

/// How every page comes and goes (docs/DESIGN_TOKENS.md, Motion): the new
/// page slides in from the end edge over the one it covers, which drifts a
/// little the other way; going back plays it in reverse. With the phone's
/// animations off, pages change at once.
final class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const new();

  /// How far the covered page drifts, as a share of its width.
  static const double coveredDrift = 0.3;

  static final Animatable<Offset> _incoming = Tween<Offset>(
    begin: const Offset(1, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  static final Animatable<Offset> _covered = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(-coveredDrift, 0),
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Duration get transitionDuration => AppDurations.slow;

  @override
  Duration get reverseTransitionDuration => AppDurations.slow;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final direction = Directionality.of(context);
    return SlideTransition(
      position: animation.drive(_incoming),
      textDirection: direction,
      child: SlideTransition(
        position: secondaryAnimation.drive(_covered),
        textDirection: direction,
        child: child,
      ),
    );
  }
}
