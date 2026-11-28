import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/feedback_cubit.dart';
import 'package:pushit/features/settings/presentation/cubit/invite_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockReferral extends Mock implements ReferralRepository;

class _MockFeedback extends Mock implements FeedbackRepository;

void main() {
  setUpAll(() => registerFallbackValue(FeedbackKind.problem));

  group('InviteCubit (H5)', () {
    test('loads the code and what it earned', () async {
      final cubit = InviteCubit(referrals: testDependencies().referral)
        ..started();
      addTearDown(cubit.close);
      await pumpEventQueue();

      expect(cubit.state.status, ViewStatus.ready);
      expect(cubit.state.referral?.code, 'LYES-4F2K');
    });

    test('shows the failure, then loads again', () async {
      final referrals = _MockReferral();
      when(referrals.referral).thenThrow(const NetworkFailure());
      final cubit = InviteCubit(referrals: referrals)..started();
      addTearDown(cubit.close);
      await pumpEventQueue();
      expect(cubit.state.status, ViewStatus.failure);

      when(referrals.referral).thenAnswer(
        (_) async => const Referral(code: 'X', joinedCount: 0, monthsEarned: 0),
      );
      await cubit.reloadTapped();
      expect(cubit.state.status, ViewStatus.ready);
    });
  });

  group('FeedbackCubit (H6)', () {
    test('starts on a problem, with device details', () {
      final cubit = FeedbackCubit(feedback: _MockFeedback());
      addTearDown(cubit.close);

      expect(cubit.state.kind, FeedbackKind.problem);
      expect(cubit.state.includesDeviceDetails, isTrue);
      expect(cubit.state.showsEmptyError, isFalse);
    });

    test('asks for a message instead of sending nothing', () async {
      final feedback = _MockFeedback();
      final cubit = FeedbackCubit(feedback: feedback);
      addTearDown(cubit.close);

      await cubit.sendTapped();

      expect(cubit.state.showsEmptyError, isTrue);
      verifyNever(
        () => feedback.send(
          any(),
          any(),
          includeDeviceDetails: any(named: 'includeDeviceDetails'),
        ),
      );
    });

    test('sends the kind, the trimmed message and the choice', () async {
      final feedback = _MockFeedback();
      when(
        () => feedback.send(
          any(),
          any(),
          includeDeviceDetails: any(named: 'includeDeviceDetails'),
        ),
      ).thenAnswer((_) async {});
      final cubit = FeedbackCubit(feedback: feedback)
        ..kindChanged(FeedbackKind.idea)
        ..messageChanged('  Dark mode for the calendar  ')
        ..deviceDetailsChanged(include: false);
      addTearDown(cubit.close);

      await cubit.sendTapped();

      verify(
        () => feedback.send(
          FeedbackKind.idea,
          'Dark mode for the calendar',
          includeDeviceDetails: false,
        ),
      ).called(1);
      expect(cubit.state.isSent, isTrue);
    });

    test('keeps the failure and lets the user send again', () async {
      final feedback = _MockFeedback();
      when(
        () => feedback.send(
          any(),
          any(),
          includeDeviceDetails: any(named: 'includeDeviceDetails'),
        ),
      ).thenThrow(const NetworkFailure());
      final cubit = FeedbackCubit(feedback: feedback)..messageChanged('Hi');
      addTearDown(cubit.close);

      await cubit.sendTapped();

      expect(cubit.state.failure, const NetworkFailure());
      expect(cubit.state.isSending, isFalse);
      expect(cubit.state.isSent, isFalse);
    });
  });
}
