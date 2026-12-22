import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/empty_state_view.dart';
import 'package:pushit/core/design_system/widgets/footer_page_body.dart';
import 'package:pushit/core/design_system/widgets/platform_logo.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/text_action_button.dart';
import 'package:pushit/core/design_system/widgets/video_thumbnail.dart';
import 'package:pushit/core/formatters.dart';
import 'package:pushit/core/l10n/date_labels.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/domain/composer_rules.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/widgets/composer_labels.dart';
import 'package:pushit/features/composer/presentation/widgets/new_post_top_bar.dart';
import 'package:pushit/features/composer/presentation/widgets/schedule_sheet.dart';

/// D4: the composer.
class ComposerView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hasAccounts = context.select<ComposerCubit, bool>(
      (cubit) => cubit.state.accounts.isNotEmpty,
    );
    return Scaffold(
      backgroundColor: context.colors.bg,
      appBar: NewPostTopBar(
        trailing: TextActionButton(
          label: l10n.composerDraftsButton,
          size: AppButtonSize.small,
          onPressed: () {
            _letTheKeyboardGo();
            unawaited(context.push(RoutePaths.composeDrafts));
          },
        ),
      ),
      body: hasAccounts
          ? const _Content()
          : EmptyStateView(
              icon: LucideIcons.userPlus,
              title: l10n.composerNoAccountsTitle,
              message: l10n.composerNoAccountsBody,
              actionLabel: l10n.composerNoAccountsAction,
              onAction: () => unawaited(context.push(RoutePaths.addAccount)),
            ),
    );
  }
}

class _Content extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<ComposerCubit>();
    final state = context.watch<ComposerCubit>().state;
    final draft = state.draft;
    final video = draft.video;
    final warnings = video == null
        ? const <DurationTooLong>[]
        : durationWarnings(state.accounts, video);
    void push(String path) {
      _letTheKeyboardGo();
      unawaited(context.push(path));
    }

    return FooterPageBody(
      footer: PrimaryButton(
        label: l10n.composerSchedule,
        onPressed: video == null || draft.platforms.isEmpty || needsTitle(draft)
            ? null
            : () => push(RoutePaths.composePostCheck),
      ),
      children: [
        Center(
          child: VideoThumbnail(
            width: AppSizes.composerPreview.width,
            image: frameImage(video?.frameAt(draft.coverAt)),
            duration: video?.duration ?? state.uploadItem?.duration,
            hasPlayIcon: true,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _PageText(
          key: const Key('composer-title'),
          label: l10n.composerTitleField,
          hint: draft.platforms.contains(PlatformId.youtube)
              ? l10n.composerTitleHint
              : l10n.composerTitleHintOptional,
          initialValue: draft.title,
          onChanged: cubit.titleChanged,
          isTitle: true,
        ),
        const SizedBox(height: AppSpacing.xs),
        _PageText(
          key: const Key('composer-caption'),
          label: l10n.composerCaptionField,
          hint: l10n.composerCaptionHint,
          initialValue: draft.caption,
          onChanged: cubit.captionChanged,
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final platform in connectedPlatforms(state.accounts))
              _PlatformToggle(
                platform: platform,
                isSelected: draft.platforms.contains(platform),
              ),
          ],
        ),
        for (final warning in warnings) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            context.tooLongLabel(warning),
            style: context.textStyles.small.copyWith(color: context.colors.sub),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        AppListRow(
          title: l10n.composerRowCaptions,
          isTitleMuted: true,
          value: l10n.composerRowCaptionsValue(ownTexts(draft)),
          hasChevron: true,
          padding: EdgeInsets.zero,
          onTap: () => push(RoutePaths.composePostCaptions),
        ),
        AppListRow(
          title: l10n.composerCoverTitle,
          isTitleMuted: true,
          value: l10n.composerCoverFrame(formatClipDuration(draft.coverAt)),
          hasChevron: true,
          padding: EdgeInsets.zero,
          onTap: () => push(RoutePaths.composePostCover),
        ),
        if (draft.platforms.contains(PlatformId.tiktok))
          AppListRow(
            title: l10n.composerRowTikTok,
            isTitleMuted: true,
            value: context.privacyLabel(draft.tiktok.privacy),
            isValueUnderlined: draft.tiktok.privacy == null,
            hasChevron: true,
            padding: EdgeInsets.zero,
            onTap: () => push(RoutePaths.composePostTikTok),
          ),
        AppListRow(
          title: l10n.composerRowWhen,
          isTitleMuted: true,
          value: context.scheduleLabel(
            draft.schedule,
            now: context.read<Clock>().now(),
          ),
          isValueUnderlined: draft.schedule == null,
          hasChevron: true,
          padding: EdgeInsets.zero,
          onTap: draft.platforms.isEmpty
              ? null
              : () => unawaited(_chooseWhen(context)),
        ),
      ],
    );
  }
}

/// Before D4 opens another screen or a sheet: a text field still focused
/// would take the focus back on return and open the keyboard again (M2).
void _letTheKeyboardGo() => FocusManager.instance.primaryFocus?.unfocus();

/// D4's When row: opens D9/D10 and keeps the choice.
Future<void> _chooseWhen(BuildContext context) async {
  _letTheKeyboardGo();
  final cubit = context.read<ComposerCubit>();
  final draft = cubit.state.draft;
  final choice = await showScheduleSheet(
    context,
    platforms: draft.platforms,
    initial: draft.schedule,
  );
  if (choice != null) cubit.scheduleChosen(choice);
}

class _PlatformToggle extends StatelessWidget {
  const new({required this.platform, required this.isSelected});

  final PlatformId platform;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = l10n.platformName(platform);
    return Semantics(
      button: true,
      selected: isSelected,
      label: isSelected
          ? l10n.composerPlatformSelected(name)
          : l10n.composerPlatformNotSelected(name),
      excludeSemantics: true,
      child: PlatformLogo(
        platform: platform,
        isSelected: isSelected,
        onTap: () => context.read<ComposerCubit>().platformToggled(platform),
      ),
    );
  }
}

/// D4's title and description (the caption): text on the page, as the
/// design draws the caption, the description growing with what is written,
/// so the rows under it stay in view. Screen readers hear each by its
/// [label].
class _PageText extends StatelessWidget {
  const new({
    required this.label,
    required this.hint,
    required this.initialValue,
    required this.onChanged,
    this.isTitle = false,
    super.key,
  });

  final String label;
  final String hint;
  final String initialValue;
  final ValueChanged<String> onChanged;

  /// One line in the strong body style, at most [maxTitleLength].
  final bool isTitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final styles = context.textStyles;
    final style = isTitle ? styles.bodyStrong : styles.body;
    return Semantics(
      label: label,
      // One line of text, but a whole tap target.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
        child: TextFormField(
          initialValue: initialValue,
          onChanged: onChanged,
          keyboardType: isTitle ? TextInputType.text : TextInputType.multiline,
          textInputAction: isTitle ? TextInputAction.next : null,
          inputFormatters: [
            if (isTitle) LengthLimitingTextInputFormatter(maxTitleLength),
          ],
          minLines: 1,
          maxLines: isTitle ? 1 : null,
          style: style.copyWith(color: colors.text),
          cursorColor: colors.text,
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
            hintText: hint,
            hintStyle: style.copyWith(color: colors.sub),
          ),
        ),
      ),
    );
  }
}

extension on BuildContext {
  String tooLongLabel(DurationTooLong warning) {
    final platform = warning.platform == PlatformId.facebook
        ? l10n.composerTooLongFacebook
        : l10n.platformName(warning.platform);
    return l10n.composerTooLong(
      platform,
      limitLabel(warning.limit),
      formatClipDuration(warning.actual),
    );
  }

  String privacyLabel(TikTokPrivacy? privacy) => switch (privacy) {
    null => l10n.composerChoose,
    TikTokPrivacy.everyone => l10n.composerTikTokEveryone,
    TikTokPrivacy.friends => l10n.composerTikTokFriends,
    TikTokPrivacy.followers => l10n.composerTikTokFollowers,
    TikTokPrivacy.onlyMe => l10n.composerTikTokOnlyMe,
  };

  String scheduleLabel(ScheduleChoice? schedule, {required DateTime now}) =>
      switch (schedule) {
        null => l10n.composerChoose,
        SameTime(:final at) => dayAndTimeLabel(at, now: now),
        PerPlatform(:final times) => l10n.composerScheduleTimes(times.length),
      };
}
