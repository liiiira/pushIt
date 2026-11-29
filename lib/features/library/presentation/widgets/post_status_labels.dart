import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';

/// A post's status words, shared by the library (F1–F4) and the calendar
/// (E1–E4). Exported from the library barrel.
extension PostStatusLabels on BuildContext {
  /// "today 19:00", "tomorrow 09:00", "yesterday 23:30" or
  /// "Tue 17 Nov, 19:00": the status-line form of F1 and E4, without the
  /// comma of `DateLabels.dayAndTimeLabel` (C5).
  String whenLabel(DateTime at, {required DateTime now}) {
    final locale = Localizations.localeOf(this).toString();
    final time = DateFormat.Hm(locale).format(at);
    return switch (relativeDayOf(at, now: now)) {
      RelativeDay.today => l10n.libraryWhenToday(time),
      RelativeDay.tomorrow => l10n.libraryWhenTomorrow(time),
      RelativeDay.yesterday => l10n.libraryWhenYesterday(time),
      RelativeDay.other => l10n.commonWhenDate(
        DateFormat('EEE d MMM', locale).format(at),
        time,
      ),
    };
  }

  /// "Publishing".
  String get publishingLabel => l10n.libraryRowPublishing;

  /// "Failed on TikTok", or "Failed on 2 platforms" for more than one.
  String failedOnLabel(List<PlatformId> platforms) => platforms.length == 1
      ? l10n.libraryRowFailedOne(l10n.platformName(platforms.single))
      : l10n.libraryRowFailedMany(platforms.length);
}
