import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_bottom_sheet.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/design_system/widgets/text_action_button.dart';
import 'package:pushit/core/l10n/l10n.dart';

/// C6: X needs a paid plan. Resolves to `true` on See plans; the caller
/// opens the plans (H2).
Future<bool> showXPaidSheet({required BuildContext context}) async {
  final l10n = context.l10n;
  final seesPlans = await showAppBottomSheet<bool>(
    context: context,
    title: l10n.accountsXTitle,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.accountsXBody,
          style: context.textStyles.body.copyWith(color: context.colors.sub),
        ),
        const SizedBox(height: AppSpacing.xl),
        PrimaryButton(
          label: l10n.accountsSeePlans,
          onPressed: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: AppSpacing.xxs),
        TextActionButton(
          label: l10n.accountsXNotNow,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    ),
  );
  return seesPlans ?? false;
}
