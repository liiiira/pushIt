import 'package:pushit/domain/entities/connected_account.dart';
import 'package:pushit/domain/entities/post_target.dart';
import 'package:pushit/domain/enums/account_mode.dart';
import 'package:pushit/domain/enums/delete_method.dart';
import 'package:pushit/domain/enums/platform_id.dart';
import 'package:pushit/domain/enums/target_status.dart';
import 'package:pushit/domain/rules/platform_capabilities.dart';

/// Whether pushIt reminds the creator to post on [platform] (D13): the
/// connected account's mode, or the platform's own method without one.
bool isAssistedOn(PlatformId platform, List<ConnectedAccount> accounts) =>
    (accounts.where((a) => a.platform == platform).firstOrNull?.mode ??
        capabilityOf(platform).publishMethod) ==
    AccountMode.assisted;

/// How a post on [platform] is deleted: what the creator posts themselves,
/// they delete themselves.
DeleteMethod deleteMethodOn(
  PlatformId platform,
  List<ConnectedAccount> accounts,
) => isAssistedOn(platform, accounts)
    ? DeleteMethod.assisted
    : capabilityOf(platform).deleteMethod;

/// How "delete everywhere" removes [target] (F6), as the server decides it
/// (publishing/deletion.py). Nothing posted yet only leaves the post, so
/// pushIt does it. A post the creator made themselves has no link, and one
/// whose account was disconnected has no sign-in left: they delete both.
DeleteMethod deleteMethodOf(
  PostTarget target,
  List<ConnectedAccount> accounts,
) => switch (target.status) {
  TargetStatus.scheduled ||
  TargetStatus.awaitingUser ||
  TargetStatus.failed => DeleteMethod.automatic,
  TargetStatus.published when target.url == null => DeleteMethod.assisted,
  _ when target.accountId == null => DeleteMethod.assisted,
  _ => deleteMethodOn(target.platform, accounts),
};
