import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/session_store.dart';
import 'package:pushit/data/remote/remote_caption_suggestions_repository.dart';
import 'package:pushit/domain/domain.dart';

import 'http/fake_server.dart';

void main() {
  late FakeServer server;
  late ApiClient api;
  late RemoteCaptionSuggestionsRepository repository;

  setUp(() {
    server = FakeServer(
      (_) => (
        200,
        jsonDecode(
          File('docs/api/examples/captions_suggestions.json')
              .readAsStringSync(),
        ),
      ),
    );
    api = ApiClient(
      baseUrl: 'http://api',
      session: MemorySessionStore(),
      adapter: server,
    );
    repository = RemoteCaptionSuggestionsRepository(api: api);
  });

  tearDown(() => api.close());

  test('asks for the platforms in order and decodes the answer', () async {
    final suggestions = await repository.suggest('First light.', {
      PlatformId.tiktok,
      PlatformId.youtube,
    });

    expect(server.to('captions/suggestions').single.data, {
      'caption': 'First light.',
      'platforms': ['youtube', 'tiktok'],
    });
    expect(suggestions, const [
      CaptionSuggestion(
        platform: PlatformId.youtube,
        text: 'First light. #shorts',
      ),
      CaptionSuggestion(
        platform: PlatformId.tiktok,
        text: 'First light. #morning #broll',
      ),
    ]);
  });

  test('a plan without variants is a limit', () async {
    server.handle = (_) => (
      403,
      {
        'error': {'code': 'limit_reached', 'message': ''},
      },
    );
    await expectLater(
      repository.suggest('Hi', {PlatformId.youtube}),
      throwsA(isA<LimitReachedFailure>()),
    );
  });
}
