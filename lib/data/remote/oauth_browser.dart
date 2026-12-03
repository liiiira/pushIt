import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:pushit/core/failures.dart';

/// Opens a platform's consent page and waits until the server's callback
/// sends the browser back into the app (docs/API.md §4.2).
abstract interface class OAuthBrowser {
  /// The `pushit://oauth?…` link the browser came back with. Throws
  /// [CanceledFailure] when the creator closes the browser instead.
  Future<Uri> open(Uri page);
}

/// A Custom Tab, through flutter_web_auth_2.
final class WebAuthBrowser implements OAuthBrowser {
  const new();

  /// Claimed by flutter_web_auth_2's `CallbackActivity` in the manifest.
  static const callbackScheme = 'pushit';

  @override
  Future<Uri> open(Uri page) async {
    try {
      final back = await FlutterWebAuth2.authenticate(
        url: page.toString(),
        callbackUrlScheme: callbackScheme,
      );
      return Uri.parse(back);
    } on PlatformException catch (error) {
      if (error.code == 'CANCELED') throw const CanceledFailure();
      throw UnknownFailure(error);
    }
  }
}
