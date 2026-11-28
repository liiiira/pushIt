import 'package:pushit/domain/domain.dart';

/// Account types that go by their display name (a YouTube channel, a
/// Facebook Page); the others go by their handle (`@lyes.makes`).
const Set<String> _namedTypes = {'channel', 'page'};

/// How C1 and C4 name [account]: "Lyes makes" or "@lyes.makes".
String accountDisplayName(ConnectedAccount account) =>
    _namedTypes.contains(account.accountType) ? account.label : account.handle;

/// Whether C1 and C4 offer Reconnect: the sign-in has run out or is about
/// to.
bool canReconnect(ConnectedAccount account) =>
    account.health != AccountHealth.connected;

/// Whole days until [account]'s sign-in runs out, rounded up (C4: "in 52
/// days"); 0 once it has; `null` when unknown.
int? signInDaysLeft(ConnectedAccount account, {required DateTime now}) {
  final expiresAt = account.signInExpiresAt;
  if (expiresAt == null) return null;
  final left = expiresAt.difference(now);
  if (left <= Duration.zero) return 0;
  return (left.inMinutes + Duration.minutesPerDay - 1) ~/
      Duration.minutesPerDay;
}
