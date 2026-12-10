import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:pushit/data/remote/push_messages.dart';

/// [PushMessages] on Firebase Cloud Messaging.
///
/// The server sends data-only messages: in the foreground they arrive on
/// [received] (the app refreshes, and G1 handles a waiting post itself); in
/// the background `firebaseBackgroundMessage` shows them. A tap on one comes
/// back through the app's notification taps, as its payload.
final class FirebasePushMessages implements PushMessages {
  new({
    required this._messaging,
    required this._foreground,
    required this._taps,
    required this._launchPayload,
  });

  final FirebaseMessaging _messaging;
  final Stream<RemoteMessage> _foreground;
  final Stream<String?> _taps;
  final Future<String?> Function() _launchPayload;

  /// Asks for the notification permission first (Android 13 and later):
  /// a token without it would bring pushes nobody sees.
  ///
  /// The server sends to registration tokens (FCM HTTP v1 `token`), which
  /// getToken and onTokenRefresh give; register() gives installation ids, for
  /// another way of sending.
  @override
  Future<String?> token() async {
    try {
      await _messaging.requestPermission();
      // ignore: deprecated_member_use, see above.
      return await _messaging.getToken();
    } on Object {
      return null;
    }
  }

  @override
  // ignore: deprecated_member_use, see token().
  Stream<String> get tokenChanges => _messaging.onTokenRefresh;

  @override
  Stream<PushMessage> get received => _foreground
      .map((message) => pushMessageFromData(message.data))
      .where((message) => message != null)
      .cast<PushMessage>();

  @override
  Stream<PushMessage> get opened => _taps
      .map(pushMessageFromPayload)
      .where((message) => message != null)
      .cast<PushMessage>();

  @override
  Future<PushMessage?> launchMessage() async =>
      pushMessageFromPayload(await _launchPayload());
}
