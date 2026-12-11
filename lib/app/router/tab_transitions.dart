import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_durations.dart';

/// The four tabs' navigators (go_router's branches). The chosen tab fades
/// through the last, as Material's "fade through" (docs/DESIGN_TOKENS.md,
/// Motion): the last fades out, then the chosen one fades in and grows to
/// full size. Each tab keeps its state; one out of view is offstage, as in
/// an `IndexedStack`. With the phone's animations off, tabs change at once.
class FadeThroughBranches extends StatefulWidget {
  const new({required this.currentIndex, required this.children, super.key});

  final int currentIndex;
  final List<Widget> children;

  /// The size the chosen tab grows from.
  static const double startScale = 0.92;

  @override
  State<FadeThroughBranches> createState() => _FadeThroughBranchesState();
}

class _FadeThroughBranchesState extends State<FadeThroughBranches>
    with SingleTickerProviderStateMixin {
  // The last tab is gone before the chosen one shows: they never cross.
  static const _outEnd = 0.35;

  static final Animatable<double> _fadeOut = Tween<double>(
    begin: 1,
    end: 0,
  ).chain(CurveTween(curve: const Interval(0, _outEnd, curve: Curves.easeOut)));
  static final Animatable<double> _fadeIn = CurveTween(
    curve: const Interval(_outEnd, 1, curve: Curves.easeOut),
  );
  static final Animatable<double> _grow =
      Tween<double>(begin: FadeThroughBranches.startScale, end: 1).chain(
        CurveTween(
          curve: const Interval(_outEnd, 1, curve: Curves.easeOutCubic),
        ),
      );

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppDurations.slow,
    value: 1,
  )..addStatusListener(_settled);

  /// The tab fading out, while it does.
  int? _leaving;

  void _settled(AnimationStatus status) {
    if (status.isCompleted && _leaving != null) {
      setState(() => _leaving = null);
    }
  }

  @override
  void didUpdateWidget(FadeThroughBranches oldWidget) {
    super.didUpdateWidget(oldWidget);
    final from = oldWidget.currentIndex;
    if (from == widget.currentIndex) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _leaving = null;
      _controller.value = 1;
      return;
    }
    _leaving = from;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final leaving = _leaving;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (index, child) in widget.children.indexed)
          _branch(
            child,
            isCurrent: index == widget.currentIndex,
            isLeaving: index == leaving,
            isMoving: leaving != null,
          ),
      ],
    );
  }

  // The same widgets around every tab, whatever it is doing, so none loses
  // its state when it comes or goes.
  Widget _branch(
    Widget child, {
    required bool isCurrent,
    required bool isLeaving,
    required bool isMoving,
  }) {
    final isShown = isCurrent || isLeaving;
    return Offstage(
      offstage: !isShown,
      child: TickerMode(
        enabled: isShown,
        child: IgnorePointer(
          ignoring: !isCurrent,
          child: ExcludeSemantics(
            excluding: !isCurrent,
            child: FadeTransition(
              opacity: switch ((isLeaving, isCurrent && isMoving)) {
                (true, _) => _controller.drive(_fadeOut),
                (false, true) => _controller.drive(_fadeIn),
                _ => kAlwaysCompleteAnimation,
              },
              child: ScaleTransition(
                scale: isCurrent && isMoving
                    ? _controller.drive(_grow)
                    : kAlwaysCompleteAnimation,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
