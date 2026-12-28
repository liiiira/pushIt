import 'package:pushit/core/failures.dart';

/// A JSON object as the API sends it.
typedef JsonMap = Map<String, Object?>;

/// Typed reads from an API object (docs/API.md §1). A missing key, a wrong
/// type or an unknown enum name throws a [FormatException], which
/// [decodeObject] and [decodeList] turn into an [UnknownFailure].
extension JsonRead on JsonMap {
  String string(String key) => _value<String>(key);

  String? stringOrNull(String key) => _valueOrNull<String>(key);

  bool boolean(String key) => _value<bool>(key);

  int integer(String key) => _value<int>(key);

  int? integerOrNull(String key) => _valueOrNull<int>(key);

  /// An ISO 8601 UTC time, as local time for the app.
  DateTime time(String key) => _parseTime(key, string(key));

  DateTime? timeOrNull(String key) {
    final value = stringOrNull(key);
    return value == null ? null : _parseTime(key, value);
  }

  /// A calendar day, `YYYY-MM-DD`, as that day at local midnight: it names a
  /// day in the creator's own time zone, not an instant.
  DateTime date(String key) => _parseDate(key, string(key));

  DateTime? dateOrNull(String key) {
    final value = stringOrNull(key);
    return value == null ? null : _parseDate(key, value);
  }

  /// A `…_ms` integer as a [Duration].
  Duration milliseconds(String key) => Duration(milliseconds: integer(key));

  Duration? millisecondsOrNull(String key) =>
      integerOrNull(key) == null ? null : milliseconds(key);

  /// The enum value whose Dart name is the string at [key].
  T named<T extends Enum>(String key, List<T> values) {
    final name = string(key);
    return values.asNameMap()[name] ??
        (throw FormatException('Unknown $T "$name" at "$key"'));
  }

  /// The enum values whose Dart names are the strings listed at [key].
  List<T> namedList<T extends Enum>(String key, List<T> values) => [
    for (final (index, name) in _value<List<Object?>>(key).indexed)
      if (name is String)
        values.asNameMap()[name] ??
            (throw FormatException('Unknown $T "$name" at "$key[$index]"'))
      else
        throw FormatException('Expected names in "$key"'),
  ];

  /// [named], or null when the value at [key] is null.
  T? namedOrNull<T extends Enum>(String key, List<T> values) =>
      stringOrNull(key) == null ? null : named(key, values);

  JsonMap object(String key) => _value<JsonMap>(key);

  List<JsonMap> objects(String key) => [
    for (final item in _value<List<Object?>>(key))
      if (item is JsonMap)
        item
      else
        throw FormatException('Expected objects in "$key"'),
  ];

  T _value<T>(String key) =>
      _valueOrNull<T>(key) ?? (throw FormatException('Missing "$key"'));

  T? _valueOrNull<T>(String key) {
    final value = this[key];
    if (value == null || value is T) return value as T?;
    throw FormatException('Expected $T at "$key", got ${value.runtimeType}');
  }

  static final _day = RegExp(r'^(\d{4})-(\d\d)-(\d\d)$');

  static DateTime _parseDate(String key, String value) {
    final match = _day.firstMatch(value);
    final day = match == null
        ? null
        : DateTime(
            int.parse(match[1]!),
            int.parse(match[2]!),
            int.parse(match[3]!),
          );
    if (day == null ||
        day.month != int.parse(match![2]!) ||
        day.day != int.parse(match[3]!)) {
      throw FormatException('Expected a day at "$key"');
    }
    return day;
  }

  static DateTime _parseTime(String key, String value) {
    final time = DateTime.tryParse(value);
    if (time == null) throw FormatException('Expected a time at "$key"');
    return time.toLocal();
  }
}

/// [time] as the API expects it: ISO 8601 in UTC.
String utcIso(DateTime time) => time.toUtc().toIso8601String();

/// [body] decoded by [decode]; an unexpected shape is an [UnknownFailure].
T decodeObject<T>(Object? body, T Function(JsonMap json) decode) {
  if (body is! JsonMap) {
    throw UnknownFailure(FormatException('Expected an object, got $body'));
  }
  try {
    return decode(body);
  } on FormatException catch (error) {
    throw UnknownFailure(error);
  }
}

/// [body], a list of objects, each decoded by [decode].
List<T> decodeList<T>(Object? body, T Function(JsonMap json) decode) {
  if (body is! List<Object?>) {
    throw UnknownFailure(FormatException('Expected a list, got $body'));
  }
  return [for (final item in body) decodeObject(item, decode)];
}
