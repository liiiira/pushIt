import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/plans/plans.dart';

part 'settings_state.dart';

/// H1: the user, the plan and its usage; sign out and delete the account
/// (H7). Once signed out, the router opens sign-in.
class SettingsCubit extends Cubit<SettingsState> {
  new({required this._auth, required this._subscription})
    : super(const SettingsState());

  final AuthRepository _auth;
  final SubscriptionRepository _subscription;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Plan? _plan;
  Usage? _usage;

  void started() {
    _subscriptions.addAll([
      _auth.watchUser().listen(
        (user) => emit(state.copyWith(user: () => user)),
      ),
      _subscription.watchSubscription().listen((subscription) {
        _plan = subscription.plan;
        _publishUsage();
      }, onError: (Object _) {}),
      _subscription.watchUsage().listen((usage) {
        _usage = usage;
        _publishUsage();
      }, onError: (Object _) {}),
    ]);
  }

  Future<void> signOutTapped() => _act(_auth.signOut);

  Future<void> deleteAccountTapped() => _act(_auth.deleteAccount);

  void _publishUsage() {
    final plan = _plan;
    final usage = _usage;
    emit(
      state.copyWith(
        plan: () => plan,
        usage: () =>
            plan == null || usage == null ? null : UsageSummary.of(plan, usage),
      ),
    );
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } on AppFailure catch (failure) {
      if (isClosed) return;
      emit(state.copyWith(actionFailure: () => failure));
      emit(state.copyWith(actionFailure: () => null));
    }
  }

  @override
  Future<void> close() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await super.close();
  }
}
