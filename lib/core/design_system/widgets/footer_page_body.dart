import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/bottom_action_bar.dart';

/// A page body that scrolls over a fixed footer of actions.
///
/// [children] are stretched to the width and scroll with
/// `AppSpacing.pageBody` around them. [footer] goes in a [BottomActionBar]
/// under them; put several buttons in a `Column` with
/// `CrossAxisAlignment.stretch`.
class FooterPageBody extends StatelessWidget {
  const new({required this.children, required this.footer, super.key});

  final List<Widget> children;
  final Widget footer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: AppSpacing.pageBody,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
        BottomActionBar(child: footer),
      ],
    );
  }
}
