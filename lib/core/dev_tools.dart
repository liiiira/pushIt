/// Debug-only controls of the fake backend, for the Developer menu. The
/// app (`lib/app`) implements them, so features never import `lib/data`.
abstract interface class DevTools {
  /// Every fake-data scenario, by name.
  List<String> get scenarioNames;

  /// The scenario the app runs on now.
  String get scenarioName;

  /// Restarts the app on [name]'s fake data, still signed in if it was.
  Future<void> switchScenario(String name);

  /// Fires the assisted reminder that G1 stands for, and returns the G2
  /// location to open.
  Future<String> simulateAssistedReminder();
}
