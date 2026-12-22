import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/core/failures.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

void main() {
  const json = <String, Object?>{
    'name': 'Lyes',
    'note': null,
    'verified': true,
    'posts': 3,
    'at': '2026-12-03T09:30:00Z',
    'duration_ms': 42500,
    'platform': 'youtube',
    'user': {'id': 'u-1'},
    'items': [
      {'id': 'a'},
      {'id': 'b'},
    ],
  };

  group('reading', () {
    test('typed values', () {
      expect(json.string('name'), 'Lyes');
      expect(json.stringOrNull('note'), isNull);
      expect(json.boolean('verified'), isTrue);
      expect(json.integer('posts'), 3);
      expect(json.object('user'), {'id': 'u-1'});
      expect(json.objects('items').map((i) => i.string('id')), ['a', 'b']);
    });

    test('a UTC time becomes local time', () {
      final at = json.time('at');

      expect(at.isUtc, isFalse);
      expect(at.toUtc(), DateTime.utc(2026, 12, 3, 9, 30));
      expect(json.timeOrNull('note'), isNull);
    });

    test('milliseconds become a Duration', () {
      expect(
        json.milliseconds('duration_ms'),
        const Duration(milliseconds: 42500),
      );
    });

    test('an enum by its Dart name', () {
      expect(json.named('platform', PlatformId.values), PlatformId.youtube);
    });

    test('a list of enums by their Dart names', () {
      const list = <String, Object?>{
        'platforms': ['tiktok', 'youtube'],
      };
      expect(list.namedList('platforms', PlatformId.values), [
        PlatformId.tiktok,
        PlatformId.youtube,
      ]);
      expect(
        () => const <String, Object?>{
          'platforms': ['myspace'],
        }.namedList('platforms', PlatformId.values),
        throwsFormatException,
      );
    });

    test('a missing key, wrong type or unknown name is a FormatException', () {
      expect(() => json.string('missing'), throwsFormatException);
      expect(() => json.string('posts'), throwsFormatException);
      expect(() => json.integer('name'), throwsFormatException);
      expect(
        () =>
            const {'platform': 'myspace'}.named('platform', PlatformId.values),
        throwsFormatException,
      );
    });
  });

  group('dates', () {
    test('a calendar day is that day, whatever the device time zone', () {
      const day = <String, Object?>{'on': '2026-12-12', 'off': null};

      expect(day.date('on'), DateTime(2026, 12, 12));
      expect(day.dateOrNull('on'), DateTime(2026, 12, 12));
      expect(day.dateOrNull('off'), isNull);
    });

    test('a time or a malformed day is not a calendar day', () {
      expect(() => json.date('at'), throwsA(isA<FormatException>()));
      expect(
        () => const <String, Object?>{'on': '2026-13-01'}.date('on'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('writing', () {
    test('times go out in UTC', () {
      final local = DateTime.utc(2026, 12, 3, 9, 30).toLocal();

      expect(utcIso(local), '2026-12-03T09:30:00.000Z');
    });
  });

  group('decodeObject', () {
    test('decodes a JSON object', () {
      expect(decodeObject({'id': 'x'}, (j) => j.string('id')), 'x');
    });

    test('an unexpected shape is an UnknownFailure', () {
      expect(
        () => decodeObject(['not', 'an', 'object'], (j) => j.string('id')),
        throwsA(isA<UnknownFailure>()),
      );
      expect(
        () => decodeObject(const {'id': 1}, (j) => j.string('id')),
        throwsA(isA<UnknownFailure>()),
      );
    });

    test('decodeList decodes a list of objects', () {
      expect(
        decodeList([
          {'id': 'a'},
          {'id': 'b'},
        ], (j) => j.string('id')),
        ['a', 'b'],
      );
      expect(
        () => decodeList(const {'id': 'a'}, (j) => j),
        throwsA(isA<UnknownFailure>()),
      );
    });
  });
}
