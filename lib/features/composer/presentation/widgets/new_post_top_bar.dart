import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/features/composer/presentation/widgets/close_composer.dart';

/// The composer's first screens (D1, D2, D3, D4): "New post", with a ×
/// that saves a draft and leaves the composer.
class NewPostTopBar extends StatelessWidget implements PreferredSizeWidget {
  const new({this.trailing, super.key});

  final Widget? trailing;

  @override
  Size get preferredSize => const Size.fromHeight(AppSizes.topBarHeight);

  @override
  Widget build(BuildContext context) => AppTopBar(
    title: context.l10n.composerNewPost,
    leading: AppTopBarLeading.close,
    onLeadingPressed: () => unawaited(closeComposerSaving(context)),
    trailing: trailing,
  );
}
