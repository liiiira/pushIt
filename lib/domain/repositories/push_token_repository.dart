/// Tells the server where to send this device's pushes (FCM).
///
/// Methods throw `AppFailure`.
abstract interface class PushTokenRepository {
  /// Registers this device's FCM [token]. Called again when it changes.
  Future<void> register(String token);
}
