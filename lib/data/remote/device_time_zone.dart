import 'package:flutter_timezone/flutter_timezone.dart';

/// The device's IANA time zone, e.g. `Africa/Algiers`, which the API uses to
/// count "this month" (docs/API.md §6). `UTC` if the device cannot say.
Future<String> deviceTimeZone() async {
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } on Object {
    return 'UTC';
  }
}
