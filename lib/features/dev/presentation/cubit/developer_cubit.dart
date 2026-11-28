import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/dev_tools.dart';
import 'package:pushit/core/preferences/app_preferences.dart';
import 'package:pushit/domain/domain.dart';

part 'developer_state.dart';

/// The Developer menu (debug builds only): switch the fake data, skip to
/// signed in, and simulate the assisted reminder (G1).
class DeveloperCubit extends Cubit<DeveloperState> {
  new({
    required this._devTools,
    required this._preferences,
    required this._auth,
  }) : super(const DeveloperState());

  /// `null` when the app runs without them (tests): only the shortcuts
  /// that need none are offered.
  final DevTools? _devTools;
  final AppPreferences _preferences;
  final AuthRepository _auth;

  /// Restarts the app on [name]'s fake data; this page goes with it.
  Future<void> scenarioSelected(String name) async {
    await _devTools?.switchScenario(name);
  }

  Future<void> skipToSignedInTapped() async {
    await _preferences.setOnboarded();
    await _auth.signInWithGoogle();
    if (isClosed) return;
    emit(const DeveloperState(isSignedIn: true));
  }

  Future<void> simulateTapped() async {
    final location = await _devTools?.simulateAssistedReminder();
    if (isClosed || location == null) return;
    emit(DeveloperState(locationToOpen: location));
    emit(const DeveloperState());
  }
}
