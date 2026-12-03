import 'dart:convert';
import 'dart:io';

/// Reads a shared case file from `docs/api/cases/` (docs/API.md §5).
///
/// The backend's tests read the same files, so a rule that drifts on either
/// side fails that side's tests.
Map<String, Object?> contractCases(String fileName) =>
    jsonDecode(File('docs/api/cases/$fileName').readAsStringSync())
        as Map<String, Object?>;

/// The list under [key], as JSON objects.
List<Map<String, Object?>> caseList(Map<String, Object?> cases, String key) =>
    (cases[key]! as List<Object?>).cast<Map<String, Object?>>();

/// Reads a response example from `docs/api/examples/` (docs/API.md §5).
Map<String, Object?> contractExample(String fileName) =>
    jsonDecode(File('docs/api/examples/$fileName').readAsStringSync())
        as Map<String, Object?>;

/// Reads a response example that is a list of JSON objects.
List<Map<String, Object?>> contractExampleList(String fileName) => (jsonDecode(
  File('docs/api/examples/$fileName').readAsStringSync(),
) as List<Object?>).cast<Map<String, Object?>>();
