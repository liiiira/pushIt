import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_radii.dart';
import 'package:pushit/core/design_system/tokens/app_spacing.dart';
import 'package:pushit/core/design_system/widgets/app_bottom_sheet.dart';
import 'package:pushit/core/design_system/widgets/app_radio.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';

/// C3: sign in (automatic) or add without signing in (assisted). Resolves
/// to the mode chosen, or `null` when dismissed.
Future<AccountMode?> showConnectModeSheet({
  required BuildContext context,
  required PlatformId platform,
}) => showAppBottomSheet<AccountMode>(
  context: context,
  title: context.l10n.accountsConnectTitle(context.l10n.platformName(platform)),
  builder: (context) => _ConnectMode(platform: platform),
);

class _ConnectMode extends StatefulWidget {
  const new({required this.platform});

  final PlatformId platform;

  @override
  State<_ConnectMode> createState() => _ConnectModeState();
}

class _ConnectModeState extends State<_ConnectMode> {
  // The sheet's own choice until Continue; no cubit for one radio pair.
  AccountMode _mode = AccountMode.automatic;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final platform = l10n.platformName(widget.platform);
    final postsNow =
        capabilityOf(widget.platform).publishMethod == AccountMode.automatic;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModeOption(
          mode: AccountMode.automatic,
          selected: _mode,
          title: l10n.accountsConnectSignIn(platform),
          body: switch (widget.platform) {
            PlatformId.instagram => l10n.accountsConnectSignInInstagram,
            _ when postsNow => l10n.accountsConnectSignInNow,
            _ => l10n.accountsConnectSignInPending(platform),
          },
          onSelected: (mode) => setState(() => _mode = mode),
        ),
        const SizedBox(height: AppSpacing.sm),
        _ModeOption(
          mode: AccountMode.assisted,
          selected: _mode,
          title: l10n.accountsConnectAssisted,
          body: l10n.accountsConnectAssistedBody(platform),
          onSelected: (mode) => setState(() => _mode = mode),
        ),
        const SizedBox(height: AppSpacing.lg),
        PrimaryButton(
          label: l10n.accountsConnectContinue,
          onPressed: () => Navigator.pop(context, _mode),
        ),
      ],
    );
  }
}

/// One mode: a radio, its name and what it does, on a `bg` card.
class _ModeOption extends StatelessWidget {
  const new({
    required this.mode,
    required this.selected,
    required this.title,
    required this.body,
    required this.onSelected,
  });

  final AccountMode mode;
  final AccountMode selected;
  final String title;
  final String body;
  final ValueChanged<AccountMode> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final styles = context.textStyles;
    const radius = BorderRadius.all(Radius.circular(AppRadii.card));
    return MergeSemantics(
      child: Material(
        color: colors.bg,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => onSelected(mode),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xxs,
              AppSpacing.xxs,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppRadio<AccountMode>(
                  value: mode,
                  groupValue: selected,
                  onChanged: onSelected,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: styles.bodyStrong.copyWith(color: colors.text),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          body,
                          style: styles.small.copyWith(color: colors.sub),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
