import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/core/view_status.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/settings/presentation/cubit/notification_settings_cubit.dart';

import '../../../../helpers/helpers.dart';

class _MockSettings extends Mock implements NotificationSettingsRepository;

const _all = NotificationPreferences(
  published: true,
  failed: true,
  reconnectReminders: true,
  assisted: true,
  weeklyPlan: false,
);

void main() {
  setUpAll(() => registerFallbackValue(_all));

  test('loads the five switches (H4)', () async {
    final cubit = NotificationSettingsCubit(
      settings: testDependencies().notificationSettings,
    )..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    expect(cubit.state.status, ViewStatus.ready);
    expect(cubit.state.preferences, isNotNull);
  });

  test('saves each switch as it changes', () async {
    final settings = testDependencies().notificationSettings;
    final cubit = NotificationSettingsCubit(settings: settings)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    for (final setting in NotificationSetting.values) {
      final before = cubit.state.preferences!.valueOf(setting);
      await cubit.toggled(setting, isOn: !before);
      expect(cubit.state.preferences!.valueOf(setting), !before);
      expect((await settings.load()).valueOf(setting), !before);
    }
  });

  test('puts a switch back when saving fails', () async {
    final settings = _MockSettings();
    when(settings.load).thenAnswer((_) async => _all);
    when(() => settings.save(any())).thenThrow(const NetworkFailure());
    final cubit = NotificationSettingsCubit(settings: settings)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    final seen = <AppFailure?>[];
    final subscription = cubit.stream.listen((s) => seen.add(s.actionFailure));
    addTearDown(subscription.cancel);

    await cubit.toggled(NotificationSetting.weeklyPlan, isOn: true);
    await pumpEventQueue();

    expect(cubit.state.preferences, _all);
    expect(seen, contains(const NetworkFailure()));
  });

  test('a failed save puts back only its own switch, and the repository '
      'ends up with what the screen shows', () async {
    final settings = _MockSettings();
    when(settings.load).thenAnswer((_) async => _all);
    final firstSave = Completer<void>();
    final saved = <NotificationPreferences>[];
    when(() => settings.save(any())).thenAnswer((invocation) {
      saved.add(
        invocation.positionalArguments.single as NotificationPreferences,
      );
      return saved.length == 1 ? firstSave.future : Future<void>.value();
    });
    final cubit = NotificationSettingsCubit(settings: settings)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();

    // Turn off "published" (its save hangs, then fails), then "failed".
    final first = cubit.toggled(NotificationSetting.published, isOn: false);
    final second = cubit.toggled(NotificationSetting.failed, isOn: false);
    await pumpEventQueue();
    firstSave.completeError(const NetworkFailure());
    await Future.wait([first, second]);

    expect(cubit.state.preferences?.published, isTrue, reason: 'put back');
    expect(cubit.state.preferences?.failed, isFalse, reason: 'kept');
    expect(saved.last, cubit.state.preferences, reason: 'what was saved');
  });

  test('shows the failure when loading fails, then loads again', () async {
    final settings = _MockSettings();
    when(settings.load).thenThrow(const NetworkFailure());
    final cubit = NotificationSettingsCubit(settings: settings)..started();
    addTearDown(cubit.close);
    await pumpEventQueue();
    expect(cubit.state.status, ViewStatus.failure);

    when(settings.load).thenAnswer((_) async => _all);
    await cubit.reloadTapped();

    expect(cubit.state.status, ViewStatus.ready);
  });
}
