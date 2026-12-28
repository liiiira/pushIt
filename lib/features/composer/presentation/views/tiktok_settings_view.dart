import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_checkbox.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_radio.dart';
import 'package:pushit/core/design_system/widgets/app_switch.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/bottom_action_bar.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/text_action_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/cubit/composer_cubit.dart';
import 'package:pushit/features/composer/presentation/widgets/composer_labels.dart';

/// D7: TikTok's posting options. Changes apply as they are made.
///
/// TikTok asks that the creator chooses only what the account allows now,
/// so they are read from TikTok as the screen opens (an automatic account
/// only): the account's name, its privacy choices, what it turned off, and
/// its longest video.
class TikTokSettingsView extends StatefulWidget {
  const new({super.key});

  @override
  State<TikTokSettingsView> createState() => _TikTokSettingsViewState();
}

class _TikTokSettingsViewState extends State<TikTokSettingsView> {
  @override
  void initState() {
    super.initState();
    unawaited(context.read<ComposerCubit>().tiktokOptionsOpened());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    final cubit = context.read<ComposerCubit>();
    final (settings, creator, status, isWaiting, video) = context
        .select<
          ComposerCubit,
          (TikTokSettings, TikTokCreator?, ViewStatus, bool, VideoAsset?)
        >(
          (cubit) => (
            cubit.state.draft.tiktok,
            cubit.state.tiktokCreator,
            cubit.state.tiktokCreatorStatus,
            cubit.state.awaitsTikTokOptions,
            cubit.state.draft.video,
          ),
        );
    final offered = creator?.privacyOptions ?? TikTokPrivacy.values;
    final privacies = TikTokPrivacy.values.where(offered.contains);
    final isOnlyMeForNow =
        creator != null &&
        offered.length == 1 &&
        offered.contains(TikTokPrivacy.onlyMe);
    final maxDuration = creator?.maxDuration;
    final isTooLong =
        maxDuration != null && video != null && video.duration > maxDuration;
    final isBranded = isBrandedContent(settings);
    final mayBeBranded = canBeBrandedContent(settings, offered: offered);
    void update(TikTokSettings next) => cubit.tiktokChanged(next);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Text(text, style: styles.bodyStrong.copyWith(color: colors.text)),
    );
    Widget note(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Text(
        text,
        style: styles.small.copyWith(color: color ?? colors.sub),
      ),
    );

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppTopBar(title: l10n.composerRowTikTok),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin,
                0,
                AppSpacing.screenMargin,
                AppSpacing.xl,
              ),
              children: [
                if (creator != null && creator.nickname.isNotEmpty)
                  note(l10n.composerTikTokPostingAs(creator.nickname)),
                if (status == ViewStatus.failure) ...[
                  note(l10n.composerTikTokOptionsFailed, color: colors.text),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextActionButton(
                      label: l10n.commonRetry,
                      size: AppButtonSize.small,
                      onPressed: () => unawaited(cubit.tiktokOptionsOpened()),
                    ),
                  ),
                ],
                if (isTooLong)
                  note(
                    l10n.composerTikTokTooLong(context.limitLabel(maxDuration)),
                    color: colors.text,
                  ),
                heading(l10n.composerTikTokWho),
                note(
                  isOnlyMeForNow
                      ? l10n.composerTikTokOnlyMeForNow
                      : l10n.composerTikTokWhoHint,
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final privacy in privacies)
                  AppRadio<TikTokPrivacy>(
                    value: privacy,
                    groupValue: settings.privacy,
                    label: l10n.tiktokPrivacyName(privacy),
                    onChanged:
                        isWaiting ||
                            (isBranded && privacy == TikTokPrivacy.onlyMe)
                        ? null
                        : (value) =>
                              update(settings.copyWith(privacy: () => value)),
                  ),
                heading(l10n.composerTikTokAllow),
                _Toggle(
                  title: l10n.composerTikTokComments,
                  value: settings.allowComments,
                  isTurnedOff: creator?.commentsOff ?? false,
                  isWaiting: isWaiting,
                  onChanged: (value) =>
                      update(settings.copyWith(allowComments: value)),
                ),
                _Toggle(
                  title: l10n.composerTikTokDuet,
                  value: settings.allowDuet,
                  isTurnedOff: creator?.duetOff ?? false,
                  isWaiting: isWaiting,
                  onChanged: (value) =>
                      update(settings.copyWith(allowDuet: value)),
                ),
                _Toggle(
                  title: l10n.composerTikTokStitch,
                  value: settings.allowStitch,
                  isTurnedOff: creator?.stitchOff ?? false,
                  isWaiting: isWaiting,
                  onChanged: (value) =>
                      update(settings.copyWith(allowStitch: value)),
                ),
                heading(l10n.composerTikTokCommercial),
                _Toggle(
                  title: l10n.composerTikTokPromotes,
                  subtitle: l10n.composerTikTokPromotesHint,
                  value: settings.isCommercial,
                  isWaiting: isWaiting,
                  onChanged: (value) =>
                      update(settings.copyWith(isCommercial: value)),
                ),
                if (settings.isCommercial) ...[
                  AppCheckbox(
                    value: settings.yourBrand,
                    label: l10n.composerTikTokYourBrand,
                    onChanged: isWaiting
                        ? null
                        : (value) =>
                              update(settings.copyWith(yourBrand: value)),
                  ),
                  AppCheckbox(
                    value: settings.brandedContent,
                    label: l10n.composerTikTokBrandedContent,
                    // One already chosen can still be undone.
                    onChanged:
                        !isWaiting && (mayBeBranded || settings.brandedContent)
                        ? (value) =>
                              update(settings.copyWith(brandedContent: value))
                        : null,
                  ),
                  if (!hasCommercialKind(settings))
                    note(l10n.composerTikTokKindNeeded, color: colors.text)
                  else
                    note(
                      isBranded
                          ? l10n.composerTikTokLabelPaid
                          : l10n.composerTikTokLabelPromotional,
                    ),
                  if (!mayBeBranded || isBranded)
                    note(l10n.composerTikTokBrandedNotPrivate),
                ],
                const SizedBox(height: AppSpacing.lg),
                note(
                  isBranded
                      ? l10n.composerTikTokMusicBranded
                      : l10n.composerTikTokMusic,
                ),
              ],
            ),
          ),
          BottomActionBar(
            child: PrimaryButton(
              label: l10n.composerDone,
              onPressed: () => context.pop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A switch row. One the account turned off in TikTok stays off and greyed;
/// one that is waiting keeps its value.
class _Toggle extends StatelessWidget {
  const new({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.isTurnedOff = false,
    this.isWaiting = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final bool isTurnedOff;
  final bool isWaiting;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final isEnabled = !isTurnedOff && !isWaiting;
    return AppListRow(
      title: title,
      subtitle: isTurnedOff ? context.l10n.composerTikTokTurnedOff : subtitle,
      padding: EdgeInsets.zero,
      trailing: AppSwitch(
        value: value && !isTurnedOff,
        onChanged: isEnabled ? onChanged : null,
      ),
      onTap: isEnabled ? () => onChanged(!value) : null,
    );
  }
}
