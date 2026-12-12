import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/design_system/theme/app_theme.dart';
import 'package:pushit/core/design_system/tokens/app_sizes.dart';
import 'package:pushit/core/design_system/widgets/app_button_size.dart';
import 'package:pushit/core/design_system/widgets/app_list_row.dart';
import 'package:pushit/core/design_system/widgets/platform_logo.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/accounts/domain/account_display.dart';

/// One account on C1: logo, platform, name and mode (or health), then a
/// check, or Reconnect when the sign-in has run out or is about to.
class AccountRow extends StatelessWidget {
  const new({
    required this.account,
    required this.onTap,
    required this.onReconnect,
    super.key,
  });

  final ConnectedAccount account;
  final VoidCallback onTap;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final status = switch (account.health) {
      AccountHealth.expired => l10n.accountsSessionExpired,
      AccountHealth.expiringSoon => l10n.accountsExpiresSoon,
      AccountHealth.connected => switch (account.mode) {
        AccountMode.automatic => l10n.accountsModeAutomatic,
        AccountMode.assisted => l10n.accountsModeAssisted,
      },
    };
    // An assisted account may have no name: its mode alone, then (M1).
    final name = accountDisplayName(account);
    return AppListRow(
      isTitleStrong: true,
      leading: PlatformLogo(
        platform: account.platform,
        size: PlatformLogoSize.small,
      ),
      title: l10n.platformName(account.platform),
      subtitle: name.isEmpty ? status : l10n.accountsRowSubtitle(name, status),
      trailing: canReconnect(account)
          ? PrimaryButton(
              label: l10n.accountsReconnectPrimary,
              size: AppButtonSize.small,
              onPressed: onReconnect,
            )
          : Icon(
              LucideIcons.check,
              size: AppSizes.icon,
              color: context.colors.text,
              semanticLabel: l10n.accountsConnected,
            ),
      onTap: onTap,
    );
  }
}
