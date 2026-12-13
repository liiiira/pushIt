import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_checkbox.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/footer_page_body.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/secondary_button.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/design_system/widgets/text_action_button.dart';
import 'package:pushit/core/design_system/widgets/video_thumbnail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/presentation/cubit/assisted_cubit.dart';
import 'package:url_launcher/url_launcher.dart';

/// Back to where G2/G3 was opened from, or home when it was opened on its
/// own (from the G1 notification).
void _leave(BuildContext context) =>
    context.canPop() ? context.pop() : context.go(RoutePaths.home);

/// G2 (assisted posting) and G3 (assisted delete).
class AssistedView extends StatelessWidget {
  const new({
    required this.platform,
    required this.mode,
    this.postIdAfterPosting,
    super.key,
  });

  /// `null` when the route named an unknown platform.
  final PlatformId? platform;
  final AssistedMode mode;

  /// The post to show once it is posted, instead of going back: set when
  /// G2 was opened from the G1 reminder, on top of any screen.
  final String? postIdAfterPosting;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = context.watch<AssistedCubit>().state;
    final platform = this.platform;
    final name = platform == null ? '' : l10n.platformName(platform);
    final post = state.post;
    return MultiBlocListener(
      listeners: [
        BlocListener<AssistedCubit, AssistedState>(
          listenWhen: (previous, current) =>
              previous.outcome != current.outcome,
          listener: (context, state) {
            final message = switch (state.outcome) {
              AssistedOutcome.done => l10n.assistedDone,
              AssistedOutcome.snoozed => l10n.assistedReminded,
              AssistedOutcome.none => null,
            };
            if (message == null) return;
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(message)));
            final shown = postIdAfterPosting;
            if (state.outcome == AssistedOutcome.done && shown != null) {
              context.go(RoutePaths.libraryPostFor(shown));
            } else {
              _leave(context);
            }
          },
        ),
        BlocListener<AssistedCubit, AssistedState>(
          listenWhen: (previous, current) =>
              current.actionFailure != null &&
              previous.actionFailure != current.actionFailure,
          listener: (context, state) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(l10n.commonActionFailed)));
            context.read<AssistedCubit>().actionFailureShown();
          },
        ),
      ],
      child: Scaffold(
        backgroundColor: context.colors.bg,
        appBar: AppTopBar(
          title: mode == AssistedMode.post
              ? l10n.assistedTitle
              : l10n.assistedDeleteTitle(name),
          leading: AppTopBarLeading.close,
          onLeadingPressed: () => _leave(context),
        ),
        body: switch (state.status) {
          ViewStatus.ready when post != null && platform != null => _Content(
            post: post,
            platform: platform,
            mode: mode,
          ),
          ViewStatus.failure when state.failure is NotFoundFailure =>
            EmptyStateView(
              icon: LucideIcons.circleCheck,
              title: l10n.assistedNotFound,
            ),
          // Offline, say: the post may well still wait, as F3 shows.
          ViewStatus.failure => ErrorStateView(
            onRetry: context.read<AssistedCubit>().started,
          ),
          _ => const SkeletonList(rowCount: 2),
        },
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const new({required this.post, required this.platform, required this.mode});

  final Post post;
  final PlatformId platform;
  final AssistedMode mode;

  /// G2: copies the caption, then the cubit opens the platform's app with
  /// the video. G3: opens the video's page; without one, the cubit opens
  /// the platform's app.
  Future<void> _open(BuildContext context) async {
    final cubit = context.read<AssistedCubit>();
    final page = post.targetFor(platform)?.url;
    if (mode == AssistedMode.post) {
      await Clipboard.setData(ClipboardData(text: post.captionFor(platform)));
    } else if (page != null) {
      try {
        await launchUrl(page, mode: LaunchMode.externalApplication);
      } on Object {
        // The steps stay on screen; the creator can open the app by hand.
      }
    }
    await cubit.openTapped();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final cubit = context.read<AssistedCubit>();
    final state = context.watch<AssistedCubit>().state;
    final name = l10n.platformName(platform);
    final isPost = mode == AssistedMode.post;
    final steps = isPost
        ? [
            l10n.assistedCaptionCopied,
            if (state.hasVideoOnPhone)
              l10n.assistedOpensWithVideo(name)
            else
              l10n.assistedOpens(name),
            l10n.assistedPaste,
          ]
        : [
            // Without the video's link, the platform opens on its home.
            if (post.targetFor(platform)?.url == null)
              l10n.assistedDeleteOpensProfile(name)
            else
              l10n.assistedDeleteOpens(name),
            l10n.assistedDeleteMenu,
          ];

    return FooterPageBody(
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(
            label: l10n.assistedOpen(name),
            onPressed: () => unawaited(_open(context)),
          ),
          const SizedBox(height: AppSpacing.xs),
          SecondaryButton(
            label: isPost ? l10n.assistedPosted : l10n.assistedDeleted,
            onPressed: () => unawaited(cubit.confirmTapped()),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextActionButton(
            label: isPost ? l10n.assistedRemind : l10n.assistedKeep(name),
            onPressed: isPost
                ? () => unawaited(cubit.remindTapped())
                : () => _leave(context),
          ),
        ],
      ),
      children: [
        Center(
          child: VideoThumbnail(
            width: AppSizes.composerPreview.width,
            image: frameImage(post.coverFrame),
            duration: post.video.duration,
            hasPlayIcon: isPost,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          isPost
              ? l10n.assistedPostHeading(post.title, name)
              : l10n.assistedDeleteHeading(post.title, name),
          style: context.textStyles.title.copyWith(color: colors.text),
        ),
        if (!isPost) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            l10n.assistedDeleteBody(name),
            style: context.textStyles.body.copyWith(color: colors.sub),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        for (final (index, label) in steps.indexed)
          AppCheckbox(
            value: state.ticked.contains(index),
            label: label,
            onChanged: (_) => cubit.stepToggled(index),
          ),
        if (isPost && platform == PlatformId.tiktok)
          if (post.tiktok case final settings?) ...[
            const SizedBox(height: AppSpacing.lg),
            _TikTokSettingsCard(settings: settings),
          ],
      ],
    );
  }
}

/// G2 on TikTok: the settings chosen in pushIt, which TikTok does not take
/// from another app, to set the same there.
class _TikTokSettingsCard extends StatelessWidget {
  const new({required this.settings});

  final TikTokSettings settings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String onOff(bool on) =>
        on ? l10n.assistedSettingOn : l10n.assistedSettingOff;
    // The rows bring their own side padding, as in the other cards.
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: AppListRow.defaultPadding.left,
              right: AppListRow.defaultPadding.right,
              top: AppListRow.defaultPadding.top,
            ),
            child: Text(
              l10n.assistedTikTokSettings,
              style: context.textStyles.bodyStrong.copyWith(
                color: context.colors.text,
              ),
            ),
          ),
          AppListRow(
            title: l10n.composerTikTokWho,
            value: switch (settings.privacy) {
              null => l10n.composerChoose,
              TikTokPrivacy.everyone => l10n.composerTikTokEveryone,
              TikTokPrivacy.friends => l10n.composerTikTokFriends,
              TikTokPrivacy.onlyMe => l10n.composerTikTokOnlyMe,
            },
          ),
          AppListRow(
            title: l10n.composerTikTokComments,
            value: onOff(settings.allowComments),
          ),
          AppListRow(
            title: l10n.composerTikTokDuet,
            value: onOff(settings.allowDuet),
          ),
          AppListRow(
            title: l10n.composerTikTokStitch,
            value: onOff(settings.allowStitch),
          ),
          AppListRow(
            title: l10n.composerTikTokCommercial,
            value: onOff(settings.isCommercial),
          ),
        ],
      ),
    );
  }
}
