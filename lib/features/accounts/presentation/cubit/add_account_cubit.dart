import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/domain/domain.dart';

part 'add_account_state.dart';

/// C2: connects an account on a platform, in the mode chosen on C3. X is
/// locked on plans without it (C6); a platform already connected is not
/// offered again.
class AddAccountCubit extends Cubit<AddAccountState> {
  new({required this._accounts, required this._subscription})
    : super(const AddAccountState());

  final AccountsRepository _accounts;
  final SubscriptionRepository _subscription;
  StreamSubscription<Subscription>? _plan;
  StreamSubscription<List<ConnectedAccount>>? _connected;

  void started() {
    _plan = _subscription.watchSubscription().listen(
      (subscription) => emit(state.copyWith(plan: () => subscription.plan)),
      onError: (Object _) {},
    );
    _connected = _accounts.watchAccounts().listen(
      (accounts) => emit(
        state.copyWith(
          connected: Set.unmodifiable({for (final a in accounts) a.platform}),
        ),
      ),
      onError: (Object _) {},
    );
  }

  Future<void> connectTapped(PlatformId platform, AccountMode mode) async {
    if (state.connecting != null || state.isConnected(platform)) return;
    emit(state.copyWith(connecting: () => platform, failure: () => null));
    try {
      await _accounts.connect(platform, mode);
      if (isClosed) return;
      emit(state.copyWith(connecting: () => null, isDone: true));
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      emit(
        state.copyWith(
          connecting: () => null,
          failure: () => failure is CanceledFailure ? null : failure,
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    await _plan?.cancel();
    await _connected?.cancel();
    await super.close();
  }
}
