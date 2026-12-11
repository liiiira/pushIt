import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/app_root.dart';
import 'package:pushit/app/data_source.dart';
import 'package:pushit/app/push/push_notifications.dart';
import 'package:pushit/core/clock.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/data/remote/google_id_token_source.dart';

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

/// `--dart-define=GOOGLE_SERVER_CLIENT_ID=...`: the Web OAuth client id the
/// API lists in `GOOGLE_CLIENT_IDS`. Empty (the default) leaves "Continue
/// with Google" off on the API (docs/BACKEND.md §6).
const googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

Future<void> main() async {
  // Release builds subset every Lucide weight font to the glyphs drawn;
  // without it the unused weights ship whole (about 3 MB).
  LucideIcons.forceCompileTimeTreeShaking();
  WidgetsFlutterBinding.ensureInitialized();
  final isRemote = DataSource.fromName(dataSourceName) == DataSource.remote;
  runApp(
    AppRoot(
      preferences: await SharedAppPreferences.load(),
      clock: const SystemClock(),
      initialScenario: Scenario.fromName(scenarioName),
      remoteApiBaseUrl: isRemote ? apiBaseUrl : null,
      // On the API only, with the Firebase dart-defines (README).
      push: isRemote
          ? await startFirebasePush(options: firebaseOptions())
          : null,
      google: isRemote
          ? GoogleIdTokenSource.forServer(googleServerClientId)
          : null,
    ),
  );
}
