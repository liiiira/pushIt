import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// Caption variants over the API (docs/API.md §4.7).
final class RemoteCaptionSuggestionsRepository
    implements CaptionSuggestionsRepository {
  const new({required this._api});

  final ApiClient _api;

  @override
  Future<List<CaptionSuggestion>> suggest(
    String caption,
    Set<PlatformId> platforms,
  ) async {
    final body = await _api.post(
      'captions/suggestions',
      body: {
        'caption': caption,
        'platforms': [
          for (final platform in PlatformId.values)
            if (platforms.contains(platform)) platform.name,
        ],
      },
    );
    return List.unmodifiable(
      decodeList(
        body,
        (json) => CaptionSuggestion(
          platform: json.named('platform', PlatformId.values),
          text: json.string('text'),
        ),
      ),
    );
  }
}
