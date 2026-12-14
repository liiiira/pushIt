import 'dart:io';

import 'package:pushit/core/app_info.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/domain/domain.dart';

/// H6's message to the team (docs/API.md §4.4).
final class RemoteFeedbackRepository implements FeedbackRepository {
  const new(this._api, {this._deviceDetails = deviceDetailsLine});

  final ApiClient _api;
  final String Function() _deviceDetails;

  @override
  Future<void> send(
    FeedbackKind kind,
    String message, {
    required bool includeDeviceDetails,
  }) async {
    await _api.post(
      'feedback',
      body: {
        'kind': kind.name,
        'message': message,
        'device_details': includeDeviceDetails ? _deviceDetails() : null,
      },
    );
  }
}

/// `pushIt <version> · android AE3A.240806.036`: the app version and the
/// system build, which H6's switch promises ("Phone model and app
/// version"); the model itself needs `device_info_plus` (Phase 3).
String deviceDetailsLine() {
  final line =
      'pushIt $appVersion · ${Platform.operatingSystem} '
      '${Platform.operatingSystemVersion}';
  return line.length <= _maxDetails ? line : line.substring(0, _maxDetails);
}

const _maxDetails = 500;
