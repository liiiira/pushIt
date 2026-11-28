import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_radio.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/theme_mode/theme_mode_cubit.dart';
import 'package:pushit/features/settings/presentation/widgets/theme_mode_labels.dart';

/// Appearance (a deviation, not on the PDF): System, Light (Fog, the
/// default) or Dark, kept by the app's [ThemeModeCubit].
class AppearancePage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.watch<ThemeModeCubit>();
    return Scaffold(
      backgroundColor: context.colors.bg,
      appBar: AppTopBar(title: l10n.settingsAppearance),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenMargin,
          AppSpacing.md,
          AppSpacing.screenMargin,
          AppSpacing.xl,
        ),
        children: [
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final mode in const [
                  ThemeMode.system,
                  ThemeMode.light,
                  ThemeMode.dark,
                ])
                  AppRadio<ThemeMode>(
                    value: mode,
                    groupValue: cubit.state,
                    label: l10n.themeModeName(mode),
                    onChanged: cubit.themeModeSelected,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            l10n.settingsAppearanceNote,
            style: context.textStyles.small.copyWith(color: context.colors.sub),
          ),
        ],
      ),
    );
  }
}
