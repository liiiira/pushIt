import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushit/app/router/route_paths.dart';
import 'package:pushit/core/l10n/l10n.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/assisted/domain/assisted_reminders.dart';
import 'package:pushit/features/assisted/presentation/cubit/assisted_cubit.dart';
import 'package:pushit/features/assisted/presentation/pages/assisted_entry.dart';
import 'package:pushit/features/assisted/presentation/widgets/reminder_notifications.dart';

/// G1: shows a notification when an assisted platform starts waiting for
/// the creator, and handles what they do with it.
///
/// - A tap copies the caption and opens G2.
/// - "Open {platform}" also opens the platform.
/// - "Remind me in 30 min" snoozes the post.
/// - Once the target no longer waits (posted from G2, snoozed, removed),
///   the notification goes.
///
/// Only when H4's assisted switch is on; the notification permission is
/// asked just before the first reminder. Targets already waiting when the
/// app starts, or when an account signs in, are not notified again.
///
/// Signed out, no reminder shows, and every notification of the app goes:
/// nothing of the account stays in the tray.
///
/// Wrap the app's router child with it (it needs `PostsRepository`,
/// `AuthRepository` and `NotificationSettingsRepository` above, and
/// `Localizations` around); it renders [child] unchanged.
class AssistedReminderListener extends StatefulWidget {
  const new({
    required this.router,
    required this.notifications,
    required this.child,
    super.key,
  });

  /// Opens G2; passed in because the router is not above the app's child.
  final GoRouter router;
  final ReminderNotifications notifications;
  final Widget child;

  @override
  State<AssistedReminderListener> createState() =>
      _AssistedReminderListenerState();
}

class _AssistedReminderListenerState extends State<AssistedReminderListener> {
  StreamSubscription<List<Post>>? _subscription;
  StreamSubscription<User?>? _user;

  /// Whether someone is signed in; `null` until the user stream says.
  bool? _isSignedIn;

  /// The posts last seen; `null` until the first emission, which is only a
  /// baseline.
  List<Post>? _posts;

  /// Completes with the first posts, or none if they fail to load: a tap
  /// that started the app comes before them.
  final Completer<List<Post>> _firstPosts = Completer();

  /// Asked once, just before the first reminder.
  Future<void>? _permission;

  PostsRepository get _repository => context.read<PostsRepository>();

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    _subscription = _repository.watchPosts().listen(
      _onPosts,
      onError: (Object _) {
        if (!_firstPosts.isCompleted) _firstPosts.complete(const []);
      },
    );
    _user = context.read<AuthRepository>().watchUser().listen(_onUser);
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_user?.cancel());
    super.dispose();
  }

  void _onUser(User? user) {
    final wasSignedIn = _isSignedIn ?? false;
    _isSignedIn = user != null;
    if (user != null) return;
    unawaited(widget.notifications.cancelAll());
    // A sign-out: the next account's first posts are a new baseline.
    if (wasSignedIn) _posts = null;
  }

  Future<void> _start() async {
    final notifications = widget.notifications;
    await notifications.initialize(onResponse: _onResponse);
    final launch = await notifications.launchResponse();
    if (launch != null && mounted) await _onResponse(launch);
  }

  void _onPosts(List<Post> posts) {
    final before = _posts;
    _posts = posts;
    if (!_firstPosts.isCompleted) _firstPosts.complete(posts);
    // Signed out, the posts only keep the baseline current.
    if (before == null || _isSignedIn == false) return;
    for (final ended in endedReminders(before, posts)) {
      unawaited(widget.notifications.cancel(ended));
    }
    final reminders = newReminders(before, posts);
    if (reminders.isNotEmpty) unawaited(_remind(reminders));
  }

  Future<void> _remind(List<AssistedReminder> reminders) async {
    final settings = context.read<NotificationSettingsRepository>();
    if (!await _wantsReminders(settings) || !mounted) return;
    await (_permission ??= widget.notifications.requestPermission());
    if (!mounted) return;
    final l10n = context.l10n;
    for (final reminder in reminders) {
      final platform = l10n.platformName(reminder.platform);
      await widget.notifications.show(
        ReminderNotice(
          reminder: reminder,
          title: l10n.assistedReminderTitle(platform),
          body: l10n.assistedReminderBody(platform, reminder.postTitle),
          openLabel: l10n.assistedOpen(platform),
          remindLabel: l10n.assistedRemind,
          channelName: l10n.assistedReminderChannel,
        ),
      );
    }
  }

  /// H4's assisted switch. On when it cannot be read: the reminder is the
  /// creator's only cue to post.
  Future<bool> _wantsReminders(NotificationSettingsRepository settings) async {
    try {
      return (await settings.load()).assisted;
    } on Object {
      return true;
    }
  }

  Future<void> _onResponse(ReminderResponse response) async {
    // The plugin can answer after this listener is gone.
    if (!mounted) return;
    final (:postId, :platform, :action) = response;
    if (action == ReminderAction.remind) {
      await _repository
          .snoozeAssisted(postId, platform, AssistedCubit.snooze)
          .catchError((Object _) {});
      return;
    }
    final posts = _posts ?? await _firstPosts.future;
    if (!mounted) return;
    final post = posts.where((p) => p.id == postId).firstOrNull;
    if (post != null) {
      await Clipboard.setData(ClipboardData(text: post.captionFor(platform)));
      if (!mounted) return;
    }
    final opensApp = action == ReminderAction.open;
    // G2 first, so it is there when the creator comes back.
    unawaited(
      widget.router.push<Object?>(
        RoutePaths.assistedFor(postId, platform.name),
        extra: AssistedEntry(
          isCaptionCopied: post != null,
          isAppOpened: opensApp,
          isFromReminder: true,
        ),
      ),
    );
    if (!opensApp) return;
    try {
      // The app with the video kept on the phone, or the platform's home.
      await context.read<AssistedVideoRepository>().open(
        platform,
        videoId: post?.video.id,
        caption: post?.captionFor(platform) ?? '',
      );
    } on Object {
      // G2 still offers "Open {platform}".
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
