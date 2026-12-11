import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/data/remote/http/auth_tokens.dart';
import 'package:pushit/data/remote/http/session_store.dart';

class _Keystore extends Mock implements FlutterSecureStorage;

void main() {
  const tokens = AuthTokens(access: 'a', refresh: 'r');
  const user = {
    'id': 'u-1',
    'name': 'Lyes',
    'email': 'l@x.co',
    'is_email_verified': true,
  };

  final stores = <String, SessionStore Function()>{
    'SecureSessionStore': () {
      FlutterSecureStorage.setMockInitialValues({});
      return SecureSessionStore();
    },
    'MemorySessionStore': MemorySessionStore.new,
  };

  for (final MapEntry(key: name, value: create) in stores.entries) {
    group(name, () {
      late SessionStore store;
      setUp(() => store = create());

      test('starts empty', () async {
        expect(await store.readTokens(), isNull);
        expect(await store.readUser(), isNull);
      });

      test('keeps the tokens and the user until cleared', () async {
        await store.writeTokens(tokens);
        await store.writeUser(user);

        expect(await store.readTokens(), tokens);
        expect(await store.readUser(), user);

        await store.clear();
        expect(await store.readTokens(), isNull);
        expect(await store.readUser(), isNull);
      });
    });
  }

  test(
    'clear deletes every key, and everything, when one delete fails',
    () async {
      final keystore = _Keystore();
      when(() => keystore.delete(key: any(named: 'key')))
          .thenAnswer((invocation) async {
            if (invocation.namedArguments[#key] == 'pushit.session.access') {
              throw Exception('Keystore refused');
            }
          });
      when(keystore.deleteAll).thenAnswer((_) async {});

      await SecureSessionStore(keystore).clear();

      for (final key in [
        'pushit.session.access',
        'pushit.session.refresh',
        'pushit.session.user',
      ]) {
        verify(() => keystore.delete(key: key)).called(1);
      }
      verify(keystore.deleteAll).called(1);
    },
  );

  test('clear never throws, even when the Keystore refuses it all', () async {
    final keystore = _Keystore();
    when(() => keystore.delete(key: any(named: 'key')))
        .thenThrow(Exception('Keystore refused'));
    when(keystore.deleteAll).thenThrow(Exception('Keystore refused'));

    await expectLater(SecureSessionStore(keystore).clear(), completes);
  });

  test('a damaged stored user reads as none', () async {
    FlutterSecureStorage.setMockInitialValues({'pushit.session.user': '{oops'});

    expect(await SecureSessionStore().readUser(), isNull);
  });
}
