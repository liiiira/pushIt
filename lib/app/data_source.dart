/// Where the app's data comes from: `--dart-define=DATA_SOURCE=fake|remote`.
enum DataSource {
  /// In-memory fakes seeded by a scenario (the default).
  fake,

  /// The pushIt API at `API_BASE_URL`.
  remote;

  /// The source named [name]; anything unknown is [fake].
  static DataSource fromName(String name) =>
      values.asNameMap()[name.trim()] ?? fake;
}

/// The API's address when [DataSource.remote] is used, without `/api/v1`.
/// The Android emulator reaches the computer's `localhost` at `10.0.2.2`.
const defaultApiBaseUrl = 'http://10.0.2.2:8000';
