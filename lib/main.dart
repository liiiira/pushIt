import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app_root.dart';
import 'package:pushit/app/data_source.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/data/fake/scenario.dart';

/// The fake-data scenario: `--dart-define=SCENARIO=<name>`, one of
/// populated (default), firstUse, freeLimit, offline, error or slow.
/// An unknown name falls back to populated.
const scenarioName = String.fromEnvironment(
  'SCENARIO',
  defaultValue: 'populated',
);

/// `--dart-define=DATA_SOURCE=remote` runs the app on the API at
/// `--dart-define=API_BASE_URL=...` (the emulator's view of the computer by
/// default). Anything else runs on the fakes.
const dataSourceName = String.fromEnvironment('DATA_SOURCE');
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: defaultApiBaseUrl,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    AppRoot(
      preferences: await SharedAppPreferences.load(),
      clock: const SystemClock(),
      initialScenario: Scenario.fromName(scenarioName),
      remoteApiBaseUrl: DataSource.fromName(dataSourceName) == DataSource.remote
          ? apiBaseUrl
          : null,
    ),
  );
}
