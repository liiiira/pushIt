import 'package:pushit/data/fake/fake_database.dart';
import 'package:pushit/domain/domain.dart';

/// Offline only in the offline scenario.
final class FakeConnectivityRepository implements ConnectivityRepository {
  const new(this._database);

  final FakeDatabase _database;

  @override
  Stream<bool> watchOnline() => _database.online.watch();
}
