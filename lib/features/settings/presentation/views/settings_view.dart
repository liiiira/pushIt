import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/app_info.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_dialog.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/initials_avatar.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/theme_mode/theme_mode_cubit.dart';
import 'package:pushit/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:pushit/features/settings/presentation/widgets/plan_card.dart';
import 'package:pushit/features/settings/presentation/widgets/theme_mode_labels.dart';

/// H1: the profile, the plan card, the settings, sign out and delete
/// account (H7). Signing out or deleting makes the router open sign-in.
class SettingsView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    final cubit = context.read<SettingsCubit>();
    final themeMode = context.watch<ThemeModeCubit>().state;
    void push(String path) => context.push(path);
    Widget icon(IconData data) =>
        Icon(data, size: AppSizes.iconSmall, color: colors.text);
    return BlocListener<SettingsCubit, SettingsState>(
      listenWhen: (previous, current) =>
          current.actionFailure != null &&
          previous.actionFailure != current.actionFailure,
      listener: (context, state) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.commonUnknownError))),
      child: Scaffold(
        backgroundColor: colors.bg,
        appBar: AppTopBar(title: l10n.settingsTitle),
        body: BlocBuilder<SettingsCubit, SettingsState>(
          builder: (context, state) {
            final user = state.user;
            final plan = state.plan;
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin,
                AppSpacing.xs,
                AppSpacing.screenMargin,
                AppSpacing.xl,
              ),
              children: [
                if (user != null)
                  Row(
                    children: [
                      InitialsAvatar(
                        name: user.name,
                        size: InitialsAvatarSize.large,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              style: styles.title.copyWith(color: colors.text),
                            ),
                            Text(
                              user.email,
                              style: styles.small.copyWith(color: colors.sub),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                if (plan != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  PlanCard(plan: plan, usage: state.usage),
                ],
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Column(
                    children: [
                      AppListRow(
                        leading: icon(LucideIcons.bell),
                        title: l10n.settingsNotifications,
                        hasChevron: true,
                        onTap: () => push(RoutePaths.notificationSettings),
                      ),
                      AppListRow(
                        leading: icon(LucideIcons.gift),
                        title: l10n.settingsInvite,
                        hasChevron: true,
                        onTap: () => push(RoutePaths.invite),
                      ),
                      AppListRow(
                        leading: icon(LucideIcons.messageSquare),
                        title: l10n.settingsFeedback,
                        hasChevron: true,
                        onTap: () => push(RoutePaths.feedback),
                      ),
                      AppListRow(
                        leading: icon(LucideIcons.sunMoon),
                        title: l10n.settingsAppearance,
                        value: l10n.themeModeName(themeMode),
                        hasChevron: true,
                        onTap: () => push(RoutePaths.appearance),
                      ),
                      AppListRow(
                        leading: icon(LucideIcons.circleQuestionMark),
                        title: l10n.settingsHelp,
                        hasChevron: true,
                        onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.settingsHelpSoon)),
                        ),
                      ),
                      if (kDebugMode)
                        AppListRow(
                          leading: icon(LucideIcons.wrench),
                          title: l10n.settingsDeveloper,
                          hasChevron: true,
                          onTap: () => push(RoutePaths.developer),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Column(
                    children: [
                      AppListRow(
                        leading: icon(LucideIcons.logOut),
                        title: l10n.settingsSignOut,
                        onTap: cubit.signOutTapped,
                      ),
                      AppListRow(
                        leading: icon(LucideIcons.trash2),
                        title: l10n.settingsDeleteAccount,
                        onTap: () async {
                          final shouldDelete = await showAppDialog<bool>(
                            context: context,
                            title: l10n.settingsDeleteTitle,
                            message: l10n.settingsDeleteMessage,
                            actions: [
                              AppDialogAction(
                                label: l10n.settingsDeleteAccount,
                                value: true,
                              ),
                              AppDialogAction(
                                label: l10n.settingsDeleteKeep,
                                value: false,
                                kind: AppDialogActionKind.text,
                              ),
                            ],
                          );
                          if (shouldDelete ?? false) {
                            await cubit.deleteAccountTapped();
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  l10n.settingsVersion(appVersion),
                  style: styles.small.copyWith(color: colors.sub),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
