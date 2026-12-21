part of 'calendar_cubit.dart';

enum CalendarMode { day, week }

final class CalendarState extends Equatable {
  const new({
    required this.selectedDay,
    DateTime? firstDay,
    this.status = ViewStatus.initial,
    this.posts = const [],
    this.accounts = const [],
    this.mode = CalendarMode.day,
    this.failure,
    this.actionFailure,
  }) : firstDay = firstDay ?? selectedDay;

  final ViewStatus status;

  /// Every post but drafts.
  final List<Post> posts;

  /// Whether pushIt posts, or the creator, depends on them.
  final List<ConnectedAccount> accounts;
  final DateTime selectedDay;

  /// The first of the seven days: today, when the calendar opened. Picking
  /// a day keeps it, so the strip does not move under the finger.
  final DateTime firstDay;
  final CalendarMode mode;
  final AppFailure? failure;

  /// Why the last reschedule or cancel was refused; shown once.
  final AppFailure? actionFailure;

  List<DateTime> get week => weekFrom(firstDay);

  List<CalendarEntry> get dayEntries => entriesOn(posts, selectedDay);

  Set<DateTime> get busyDays => daysWithPosts(posts);

  CalendarState copyWith({
    ViewStatus? status,
    List<Post>? posts,
    List<ConnectedAccount>? accounts,
    DateTime? selectedDay,
    DateTime? firstDay,
    CalendarMode? mode,
    AppFailure? Function()? failure,
    AppFailure? Function()? actionFailure,
  }) => CalendarState(
    status: status ?? this.status,
    posts: posts != null ? List.unmodifiable(posts) : this.posts,
    accounts: accounts != null ? List.unmodifiable(accounts) : this.accounts,
    selectedDay: selectedDay ?? this.selectedDay,
    firstDay: firstDay ?? this.firstDay,
    mode: mode ?? this.mode,
    failure: failure != null ? failure() : this.failure,
    actionFailure: actionFailure != null ? actionFailure() : this.actionFailure,
  );

  @override
  List<Object?> get props => [
    status,
    posts,
    accounts,
    selectedDay,
    firstDay,
    mode,
    failure,
    actionFailure,
  ];
}
