import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_segmented_control.dart';
import 'package:pushit/core/design_system/widgets/bottom_action_bar.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/cubit/drafts_cubit.dart';
import 'package:pushit/features/composer/presentation/cubit/pick_video_cubit.dart';
import 'package:pushit/features/composer/presentation/widgets/close_composer.dart';
import 'package:pushit/features/composer/presentation/widgets/composer_labels.dart';
import 'package:pushit/features/composer/presentation/widgets/drafts_list.dart';
import 'package:pushit/features/composer/presentation/widgets/new_post_top_bar.dart';

/// D1: Pick video, with the Gallery and Drafts tabs. The Gallery tab opens
/// Android's photo picker instead of the design's grid, so the app asks for
/// no media permission (#130; docs/SCREENS.md deviation).
class PickVideoView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pick = context.watch<PickVideoCubit>().state;
    final draftCount = context.select<DraftsCubit, int>(
      (cubit) => cubit.state.drafts.length,
    );
    return PopScope(
      // D1 is the composer's first screen, so Android back leaves it from
      // here: save a draft first, as × does.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(closeComposerSaving(context));
      },
      child: BlocListener<PickVideoCubit, PickVideoState>(
        listenWhen: (previous, current) =>
            previous.picked != current.picked ||
            previous.failure != current.failure,
        listener: (context, state) {
          final picked = state.picked;
          if (picked != null) {
            context.read<ComposerCubit>().uploadStarted(picked);
            context.read<PickVideoCubit>().pickHandled();
            unawaited(context.push(RoutePaths.composeUpload));
          } else if (state.failure != null) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(l10n.commonActionFailed)));
          }
        },
        child: Scaffold(
          backgroundColor: context.colors.bg,
          appBar: const NewPostTopBar(),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenMargin,
                  AppSpacing.xs,
                  AppSpacing.screenMargin,
                  AppSpacing.md,
                ),
                child: AppSegmentedControl<PickVideoTab>(
                  segments: [
                    AppSegment(
                      value: PickVideoTab.gallery,
                      label: l10n.composerTabGallery,
                    ),
                    AppSegment(
                      value: PickVideoTab.drafts,
                      label: l10n.composerTabDrafts(draftCount),
                    ),
                  ],
                  selected: pick.tab,
                  onChanged: context.read<PickVideoCubit>().tabChanged,
                ),
              ),
              Expanded(
                child: switch (pick.tab) {
                  PickVideoTab.gallery => EmptyStateView(
                    icon: LucideIcons.video,
                    title: l10n.composerPickTitle,
                    message: l10n.composerGalleryHint(
                      l10n.composerMegabytes(megabytesOf(maxVideoSizeBytes)),
                    ),
                  ),
                  PickVideoTab.drafts => const DraftsList(),
                },
              ),
              if (pick.tab == PickVideoTab.gallery)
                BottomActionBar(
                  child: PrimaryButton(
                    label: l10n.composerChooseVideo,
                    onPressed: pick.isPicking
                        ? null
                        : () => unawaited(
                            context.read<PickVideoCubit>().chooseTapped(),
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
