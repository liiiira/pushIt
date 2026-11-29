import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';

/// The body of a screen about one post (F3, F5, F6): a skeleton while the
/// post loads, "This post no longer exists." once it is gone, an error with
/// retry for any other failure, then [content].
class PostLoadView extends StatelessWidget {
  const new({
    required this.status,
    required this.failure,
    required this.onRetry,
    required this.skeletonRows,
    required this.content,
    super.key,
  });

  final ViewStatus status;
  final AppFailure? failure;
  final VoidCallback onRetry;
  final int skeletonRows;

  /// Shown once [status] is ready; the skeleton stays while it is `null`.
  final Widget? content;

  @override
  Widget build(BuildContext context) {
    final content = this.content;
    return switch (status) {
      ViewStatus.failure when failure is NotFoundFailure => EmptyStateView(
        icon: LucideIcons.fileX,
        title: context.l10n.libraryDetailNotFound,
      ),
      ViewStatus.failure => ErrorStateView(onRetry: onRetry),
      ViewStatus.ready when content != null => content,
      _ => SkeletonList(rowCount: skeletonRows),
    };
  }
}
