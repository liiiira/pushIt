import 'package:flutter/services.dart';

/// The app's version name: `pubspec.yaml`'s, which the build passes on
/// (`appBuildName`), so a release changes it there only. Settings shows it
/// (H1).
const String appVersion = appBuildName ?? 'dev';

/// The small icon of pushIt's notifications: the layers mark in white
/// (`res/drawable/ic_notification.xml`), as Android draws it as a mask.
const String notificationIcon = '@drawable/ic_notification';
