import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_switch.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/design_system/widgets/error_state_view.dart';
import 'package:pushit/core/design_system/widgets/skeleton_list.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/features/settings/presentation/cubit/notification_settings_cubit.dart';

/// H4: one switch per kind of notification, saved as it changes.
class NotificationSettingsView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<NotificationSettingsCubit>();
    (String, String) textOf(NotificationSetting setting) => switch (setting) {
      NotificationSetting.published => (
        l10n.settingsNotifyPublished,
        l10n.settingsNotifyPublishedBody,
      ),
      NotificationSetting.failed => (
        l10n.settingsNotifyFailed,
        l10n.settingsNotifyFailedBody,
      ),
      NotificationSetting.reconnectReminders => (
        l10n.settingsNotifyReconnect,
        l10n.settingsNotifyReconnectBody,
      ),
      NotificationSetting.assisted => (
        l10n.settingsNotifyAssisted,
        l10n.settingsNotifyAssistedBody,
      ),
      NotificationSetting.weeklyPlan => (
        l10n.settingsNotifyWeekly,
        l10n.settingsNotifyWeeklyBody,
      ),
    };
    return BlocListener<NotificationSettingsCubit, NotificationSettingsState>(
      listenWhen: (previous, current) =>
          current.actionFailure != null &&
          previous.actionFailure != current.actionFailure,
      listener: (context, state) =>
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.settingsSaveFailed))),
      child: Scaffold(
        backgroundColor: context.colors.bg,
        appBar: AppTopBar(title: l10n.settingsNotifications),
        body: BlocBuilder<NotificationSettingsCubit, NotificationSettingsState>(
          builder: (context, state) {
            final preferences = state.preferences;
            return switch (state.status) {
              ViewStatus.failure => ErrorStateView(onRetry: cubit.reloadTapped),
              ViewStatus.ready when preferences != null => ListView(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                children: [
                  for (final setting in NotificationSetting.values)
                    _SwitchRow(
                      text: textOf(setting),
                      isOn: preferences.valueOf(setting),
                      onChanged: (isOn) => cubit.toggled(setting, isOn: isOn),
                    ),
                ],
              ),
              _ => const SkeletonList(),
            };
          },
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const new({required this.text, required this.isOn, required this.onChanged});

  final (String, String) text;
  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final (title, subtitle) = text;
    return AppListRow(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screenMargin,
        vertical: AppSpacing.sm,
      ),
      title: title,
      subtitle: subtitle,
      trailing: AppSwitch(value: isOn, onChanged: onChanged),
      onTap: () => onChanged(!isOn),
    );
  }
}
