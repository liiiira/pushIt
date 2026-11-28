import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';

/// Leaves the composer: back to where it was opened from, or home when
/// it was the first screen.
///
/// The composer's screens live in a nested navigator, so the top bar's
/// default "close" (pop the nearest navigator) cannot leave it from its
/// first screen; this pops the root navigator instead.
void closeComposer(BuildContext context) {
  final root = Navigator.of(context, rootNavigator: true);
  if (root.canPop()) {
    root.pop();
  } else {
    context.go(RoutePaths.home);
  }
}

/// The composer's × (D1, D2, D4): saves the post as a draft when it has a
/// video ("Drafts are saved automatically"), then leaves.
Future<void> closeComposerSaving(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = context.l10n.composerSavedDraft;
  final saved = await context.read<ComposerCubit>().closeTapped();
  if (!context.mounted) return;
  closeComposer(context);
  if (saved) messenger.showSnackBar(SnackBar(content: Text(message)));
}
