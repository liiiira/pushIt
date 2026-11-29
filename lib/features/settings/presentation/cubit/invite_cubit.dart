import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';

part 'invite_state.dart';

/// H5: the user's invite code and what it earned.
class InviteCubit extends Cubit<InviteState> {
  new({required this._referrals}) : super(const InviteState());

  final ReferralRepository _referrals;

  void started() => unawaited(_load());

  /// I3: loads the code again.
  Future<void> reloadTapped() => _load();

  Future<void> _load() async {
    emit(state.copyWith(status: ViewStatus.loading, failure: () => null));
    try {
      final referral = await _referrals.referral();
      if (isClosed) return;
      emit(state.copyWith(status: ViewStatus.ready, referral: () => referral));
    } on Object catch (error) {
      final failure = AppFailure.from(error);
      if (isClosed) return;
      emit(state.copyWith(status: ViewStatus.failure, failure: () => failure));
    }
  }
}
