import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app_root.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    AppRoot(
      preferences: await SharedAppPreferences.load(),
      clock: const SystemClock(),
      initialScenario: Scenario.fromName(scenarioName),
    ),
  );
}
