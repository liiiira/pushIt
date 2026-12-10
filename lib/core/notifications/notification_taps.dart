import 'dart:async';

/// Every tap on one of the app's notifications, whatever showed it, as its
/// payload. flutter_local_notifications takes one tap callback for the whole
/// app: G1's reminders own it and pass each tap on here, so push
/// notifications (`FirebasePushMessages.opened`) hear theirs too.
abstract final class NotificationTaps {
  static final StreamController<String?> _payloads =
      StreamController.broadcast();

  static Stream<String?> get payloads => _payloads.stream;

  static void add(String? payload) => _payloads.add(payload);
}
