import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// `docs/api/examples/accounts_list.json`, one item.
ConnectedAccount accountFromJson(JsonMap json) => ConnectedAccount(
  id: json.string('id'),
  platform: json.named('platform', PlatformId.values),
  handle: json.string('handle'),
  label: json.string('label'),
  accountType: json.string('account_type'),
  mode: json.named('mode', AccountMode.values),
  health: json.named('health', AccountHealth.values),
  signInExpiresAt: json.timeOrNull('sign_in_expires_at'),
);
