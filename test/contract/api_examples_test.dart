// Checks B's response examples (docs/API.md §4.5-§4.7) against the wire
// conventions of §1. The decoders of lib/data/remote will read the same files.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';

const _examples = [
  'uploads_create',
  'uploads_parts',
  'uploads_get',
  'uploads_complete',
  'posts_list',
  'posts_get',
  'posts_schedule',
  'posts_reschedule',
  'posts_edit',
  'posts_deletion',
  'posts_retry',
  'drafts_save',
  'captions_suggestions',
];

final _snakeCase = RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$');
final _utc = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$');
final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

Set<String> _names(List<Enum> values) => values.map((v) => v.name).toSet();

final Map<String, Set<String>> _enums = {
  'platform': _names(PlatformId.values),
  'status': _names(TargetStatus.values),
  'failure_reason': _names(TargetFailureReason.values),
  'privacy': _names(TikTokPrivacy.values),
  'method': _names(DeleteMethod.values),
  'outcome': _names([...EditOutcome.values, ...DeletionOutcome.values]),
};

void _check(Object? value, String path) {
  if (value is List<dynamic>) {
    for (final (index, item) in value.indexed) {
      _check(item, '$path[$index]');
    }
  } else if (value is Map<String, dynamic>) {
    for (final MapEntry(:key, value: field) in value.entries) {
      final at = '$path.$key';
      expect(key, matches(_snakeCase), reason: at);
      if (field != null) {
        if (key.endsWith('_at') || key == 'as_of') {
          expect(field, matches(_utc), reason: at);
        }
        if (key.endsWith('_ms') || key.endsWith('_bytes')) {
          expect(field, isA<int>(), reason: at);
        }
        if (key == 'id' || key.endsWith('_id')) {
          expect(field, matches(_uuid), reason: at);
        }
        if (_enums[key] case final names?) {
          expect(names, contains(field), reason: at);
        }
      }
      _check(field, at);
    }
  }
}

void main() {
  for (final name in _examples) {
    test('$name follows the wire conventions', () {
      final file = File('docs/api/examples/$name.json');
      _check(jsonDecode(file.readAsStringSync()), name);
    });
  }
}
