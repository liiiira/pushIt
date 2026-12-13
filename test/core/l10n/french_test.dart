import 'dart:convert';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pushit/app/app_repositories.dart';
import 'package:pushit/core/design_system/widgets/primary_button.dart';
import 'package:pushit/core/l10n/date_labels.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/core/l10n/number_labels.dart';
import 'package:pushit/core/theme_mode/theme_mode_cubit.dart';
import 'package:pushit/data/fake/scenario.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/auth/presentation/pages/sign_in_page.dart';
import 'package:pushit/features/home/presentation/pages/home_page.dart';
import 'package:pushit/features/settings/presentation/pages/settings_page.dart';

import '../../helpers/helpers.dart';

const Locale _french = Locale('fr');

final AppLocalizations _fr = lookupAppLocalizations(_french);

Map<String, Object?> _arb(String locale) =>
    jsonDecode(File('lib/core/l10n/arb/app_$locale.arb').readAsStringSync())
        as Map<String, Object?>;

/// The messages of an ARB file, without its `@` metadata.
Map<String, String> _messages(Map<String, Object?> arb) => {
  for (final MapEntry(:key, :value) in arb.entries)
    if (!key.startsWith('@')) key: value! as String,
};

/// Keys whose French text is, rightly, the English one: names, units and
/// pure layouts of placeholders.
const Set<String> _sameInBothLanguages = {
  'accountsDetailMode',
  'accountsKindFacebook',
  'accountsRowSubtitle',
  'accountsTypePage',
  'activityWithReason',
  'commonAppName',
  'commonPlanPro',
  'commonPlanStudio',
  'commonPlatformBluesky',
  'commonPlatformFacebook',
  'commonPlatformInstagram',
  'commonPlatformLinkedIn',
  'commonPlatformThreads',
  'commonPlatformTikTok',
  'commonPlatformX',
  'commonPlatformYouTube',
  'composerCaptionField',
  'composerDraftLine',
  'composerListComma',
  'composerListSentences',
  'composerMinutes',
  'composerSeconds',
  'composerTooLongFacebook',
  'composerUploadPause',
  'composerWhenMinute',
  'homeNoTime',
  'libraryDeletingSummary',
  'libraryEditCaptionField',
  'libraryEditScopeCaption',
  'libraryRowWithTime',
  'settingsNotifications',
  'settingsVersion',
};

/// One argument of an ICU message: `{name}` (no [type]) or
/// `{name, plural|select, selector{message} ...}`.
final class _Argument {
  const new(this.name, this.type, this.cases);

  final String name;
  final String type;
  final Map<String, List<_Argument>> cases;

  /// Every argument name in this argument and its cases.
  Iterable<String> get names sync* {
    yield name;
    for (final arguments in cases.values) {
      for (final argument in arguments) {
        yield* argument.names;
      }
    }
  }

  /// The plural and select structure, without simple arguments: a case
  /// may name its count in one language and spell it out in the other.
  String get shape {
    if (type.isEmpty) return '';
    final inner = [
      for (final MapEntry(:key, :value) in cases.entries)
        '$key{${value.map((a) => a.shape).where((s) => s.isNotEmpty).join()}}',
    ]..sort();
    return '{$name,$type,${inner.join()}}';
  }
}

/// Parses the arguments of an ICU [message] (gen-l10n without escaping).
List<_Argument> _parse(String message) {
  var i = 0;

  void skipSpaces() {
    while (message[i] == ' ') {
      i++;
    }
  }

  late _Argument Function() argument;

  List<_Argument> body() {
    final arguments = <_Argument>[];
    while (i < message.length && message[i] != '}') {
      if (message[i] == '{') {
        i++;
        arguments.add(argument());
      } else {
        i++;
      }
    }
    return arguments;
  }

  argument = () {
    final start = i;
    while (message[i] != '}' && message[i] != ',') {
      i++;
    }
    final name = message.substring(start, i).trim();
    if (message[i] == '}') {
      i++;
      return _Argument(name, '', const {});
    }
    i++;
    final typeStart = i;
    while (message[i] != ',') {
      i++;
    }
    final type = message.substring(typeStart, i).trim();
    i++;
    final cases = <String, List<_Argument>>{};
    skipSpaces();
    while (message[i] != '}') {
      final selectorStart = i;
      while (message[i] != '{') {
        i++;
      }
      final selector = message.substring(selectorStart, i).trim();
      i++;
      cases[selector] = body();
      i++;
      skipSpaces();
    }
    i++;
    return _Argument(name, type, cases);
  };

  return body();
}

Iterable<_Argument> _plurals(List<_Argument> arguments) sync* {
  for (final argument in arguments) {
    if (argument.type == 'plural') yield argument;
    for (final nested in argument.cases.values) {
      yield* _plurals(nested);
    }
  }
}

Future<void> _pumpSignIn(WidgetTester tester, TestLayout layout) =>
    tester.pumpApp(
      const SignInPage(),
      layout: layout,
      locale: _french,
      repositories: [
        RepositoryProvider<AuthRepository>.value(value: _MockAuth()),
      ],
    );

class _MockAuth extends Mock implements AuthRepository;

void main() {
  group('app_fr.arb', () {
    final en = _arb('en');
    final fr = _arb('fr');
    final english = _messages(en);
    final french = _messages(fr);

    test('is French, with no metadata of its own', () {
      expect(fr['@@locale'], 'fr');
      expect(
        fr.keys.where((key) => key.startsWith('@') && key != '@@locale'),
        isEmpty,
      );
    });

    test('translates every English message, and nothing else', () {
      expect(
        english.keys.toSet().difference(french.keys.toSet()),
        isEmpty,
        reason: 'missing in French',
      );
      expect(
        french.keys.toSet().difference(english.keys.toSet()),
        isEmpty,
        reason: 'not in the English template',
      );
    });

    test('keeps every placeholder of the English message', () {
      for (final MapEntry(:key, :value) in english.entries) {
        final metadata = en['@$key'] as Map<String, Object?>?;
        final placeholders =
            (metadata?['placeholders'] as Map<String, Object?>?)?.keys ??
            const <String>[];
        final names = {for (final a in _parse(french[key]!)) ...a.names};
        expect(names, {
          ...placeholders,
        }, reason: '$key: "${french[key]}" for "$value"');
      }
    });

    test('keeps the plural and select cases of the English message', () {
      for (final MapEntry(:key, :value) in english.entries) {
        String shapes(String message) =>
            _parse(message).map((a) => a.shape).join();
        expect(shapes(french[key]!), shapes(value), reason: key);
      }
    });

    test('never spells out "1" in an =1 case without an =0 case', () {
      // French plural rules put 0 in the "one" category, which gen-l10n
      // fills from "=1": a literal "1" there would read "1 vue" for 0 views.
      for (final MapEntry(:key, :value) in french.entries) {
        for (final plural in _plurals(_parse(value))) {
          final one = plural.cases['=1'];
          if (one == null || plural.cases.containsKey('=0')) continue;
          expect(one, isNotEmpty, reason: '$key: "$value"');
        }
      }
    });

    test('differs from English except for names and units', () {
      final same = {
        for (final MapEntry(:key, :value) in english.entries)
          if (french[key] == value) key,
      };
      expect(same, _sameInBothLanguages);
    });
  });

  group('French plurals', () {
    test('take the singular for 0 and 1, the plural from 2', () {
      expect(_fr.libraryTargetViews(0, '0'), '0 vue');
      expect(_fr.libraryTargetViews(1, '1'), '1 vue');
      expect(_fr.libraryTargetViews(2, '2'), '2 vues');
      expect(_fr.homeLastSevenDays(0), '7 derniers jours · 0 compte');
      expect(_fr.homeLastSevenDays(4), '7 derniers jours · 4 comptes');
    });

    test('keep the English zero case', () {
      expect(_fr.composerRowCaptionsValue(0), 'Aucun');
      expect(_fr.composerRowCaptionsValue(1), '1 modification');
    });
  });

  testWidgets('formats dates and numbers the French way', (tester) async {
    late BuildContext context;
    await tester.pumpApp(
      Builder(
        builder: (built) {
          context = built;
          return const SizedBox.shrink();
        },
      ),
      locale: _french,
    );
    final now = DateTime(2026, 11, 12, 15, 48);

    expect(
      context.dayAndTimeLabel(DateTime(2026, 11, 12, 19), now: now),
      'aujourd’hui à 19:00',
    );
    expect(
      context.dayAndTimeLabel(DateTime(2026, 11, 17, 19), now: now),
      'mar. 17 nov. à 19:00',
    );
    expect(context.groupedNumber(12480), '12 480');
  });

  testAcrossLayouts('A5 in French', (tester, layout) async {
    await _pumpSignIn(tester, layout);

    for (final text in [
      _fr.authSignInTitle,
      _fr.authSignInSubtitle,
      _fr.authEmailLabel,
      _fr.authPasswordLabel,
      _fr.authSignInForgot,
      _fr.authGoogle,
      _fr.authSignInCreate,
      _fr.authSignInButton,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Sign in'), findsNothing);

    await tester.tap(find.widgetWithText(PrimaryButton, _fr.authSignInButton));
    await tester.pump();

    expect(find.text(_fr.authEmailEmpty), findsOneWidget);
    expect(find.text(_fr.authPasswordEmpty), findsOneWidget);
  });

  testAcrossLayouts('B1 in French', (tester, layout) async {
    final dependencies = testDependencies();
    await tester.runAsync(dependencies.auth.signInWithGoogle);
    await tester.pumpApp(
      const HomePage(),
      layout: layout,
      locale: _french,
      repositories: repositoryProvidersOf(dependencies),
    );
    await tester.pump();
    await tester.pump();

    for (final text in [
      _fr.homeNextPostToday,
      '19:00',
      _fr.homeCountdownHours(3, 12),
      _fr.homePostDetails('1:42', 3),
      _fr.homeReconnectNeeded('TikTok'),
      _fr.homeFix,
      _fr.homeLastSevenDays(4),
      NumberFormat.decimalPattern('fr').format(12480),
      _fr.homeViews,
      _fr.homeLikes,
      _fr.homeComments,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byTooltip(_fr.homeActivity), findsOneWidget);
    expect(find.text('Next post · today'), findsNothing);
  });

  testAcrossLayouts('H1 in French', (tester, layout) async {
    final dependencies = testDependencies(scenario: Scenario.freeLimit);
    await tester.runAsync(dependencies.auth.signInWithGoogle);
    await tester.pumpApp(
      BlocProvider(
        create: (_) => ThemeModeCubit(InMemoryAppPreferences()),
        child: const SettingsPage(),
      ),
      layout: layout,
      locale: _french,
      router: MockGoRouter(),
      repositories: repositoryProvidersOf(dependencies),
    );
    await tester.pump();
    await tester.pump();

    for (final text in [
      _fr.settingsTitle,
      _fr.settingsPlanName(_fr.commonPlanFree),
      _fr.commonSeePlans,
      _fr.settingsUsageLimited(10, 10, 3, 3),
      _fr.settingsNotifications,
      _fr.settingsInvite,
      _fr.settingsFeedback,
      _fr.settingsAppearance,
      _fr.settingsThemeLight,
      _fr.settingsHelp,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    for (final text in [_fr.settingsSignOut, _fr.settingsDeleteAccount]) {
      await tester.scrollUntilVisible(find.text(text), 100);
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Settings'), findsNothing);
  });
}
