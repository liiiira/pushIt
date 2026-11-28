import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_card.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/app_radio.dart';
import 'package:pushit/core/design_system/widgets/app_top_bar.dart';
import 'package:pushit/core/dev_tools.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/dev/presentation/cubit/developer_cubit.dart';

/// The Developer menu (debug builds only; SCREENS.md, extra routes).
class DeveloperPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => DeveloperCubit(
      devTools: context.read<DevTools?>(),
      preferences: context.read<AppPreferences>(),
      auth: context.read<AuthRepository>(),
    ),
    child: const _DeveloperView(),
  );
}

class _DeveloperView extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final styles = context.textStyles;
    final cubit = context.read<DeveloperCubit>();
    final devTools = context.read<DevTools?>();
    return BlocListener<DeveloperCubit, DeveloperState>(
      listener: (context, state) {
        final location = state.locationToOpen;
        if (location != null) {
          unawaited(context.push(location));
        } else if (state.isSignedIn) {
          context.go(RoutePaths.home);
        }
      },
      child: Scaffold(
        backgroundColor: colors.bg,
        appBar: AppTopBar(title: l10n.devMenuTitle),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.md,
            AppSpacing.screenMargin,
            AppSpacing.xl,
          ),
          children: [
            if (devTools != null) ...[
              Text(
                l10n.devMenuScenario,
                style: styles.small.copyWith(color: colors.sub),
              ),
              const SizedBox(height: AppSpacing.xs),
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final name in devTools.scenarioNames)
                      AppRadio<String>(
                        value: name,
                        groupValue: devTools.scenarioName,
                        label: name,
                        onChanged: cubit.scenarioSelected,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  AppListRow(
                    title: l10n.devMenuSkipSignIn,
                    subtitle: l10n.devMenuSkipSignInBody,
                    hasChevron: true,
                    onTap: cubit.skipToSignedInTapped,
                  ),
                  if (devTools != null)
                    AppListRow(
                      title: l10n.devMenuSimulate,
                      subtitle: l10n.devMenuSimulateBody,
                      hasChevron: true,
                      onTap: cubit.simulateTapped,
                    ),
                  AppListRow(
                    title: l10n.devMenuGallery,
                    hasChevron: true,
                    onTap: () => context.push(RoutePaths.devComponents),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.devMenuNote,
              style: styles.small.copyWith(color: colors.sub),
            ),
          ],
        ),
      ),
    );
  }
}
