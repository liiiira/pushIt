import 'package:pushit/data/fake/fake_database.dart';
import 'package:pushit/domain/domain.dart';

/// Keeps the last token, so tests can check it.
final class FakePushTokenRepository implements PushTokenRepository {
  new(this._database);

  final FakeDatabase _database;
  String? _lastToken;

  /// The last token registered; `null` before the first.
  String? get lastToken => _lastToken;

  @override
  Future<void> register(String token) =>
      _database.act(() => _lastToken = token);
}
