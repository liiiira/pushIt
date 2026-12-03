import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/oauth_browser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_web_auth_2');
  final opened = <Map<Object?, Object?>>[];
  final page = Uri.parse('http://api/oauth/sandbox/consent?state=s1');

  /// The Custom Tab: [answer] is what `authenticate` returns or throws.
  void browserAnswers(Object? Function() answer) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'authenticate') return null;
          opened.add(call.arguments as Map<Object?, Object?>);
          return answer();
        });
  }

  tearDown(() {
    opened.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('opens the page and returns the link it came back with', () async {
    browserAnswers(() => 'pushit://oauth?result=r1');

    final back = await const WebAuthBrowser().open(page);

    expect(back.queryParameters, {'result': 'r1'});
    expect(opened.single['url'], page.toString());
    expect(opened.single['callbackUrlScheme'], 'pushit');
  });

  test('closing the browser is a CanceledFailure', () async {
    browserAnswers(() => throw PlatformException(code: 'CANCELED'));

    await expectLater(
      const WebAuthBrowser().open(page),
      throwsA(isA<CanceledFailure>()),
    );
  });

  test('any other browser error is an UnknownFailure', () async {
    browserAnswers(() => throw PlatformException(code: 'EUNKNOWN'));

    await expectLater(
      const WebAuthBrowser().open(page),
      throwsA(isA<UnknownFailure>()),
    );
  });
}
