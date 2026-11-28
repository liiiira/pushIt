import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:pushit/domain/domain.dart';

/// How much of a plan is used (H1's plan card).
final class UsageSummary extends Equatable {
  const new({
    required this.videosUsed,
    required this.accountsUsed,
    required this.accountLimit,
    this.videoLimit,
  });

  factory of(Plan plan, Usage usage) => UsageSummary(
    videosUsed: usage.postsThisMonth,
    videoLimit: plan.monthlyPostLimit,
    accountsUsed: usage.connectedAccounts,
    accountLimit: plan.accountLimit,
  );

  final int videosUsed;

  /// `null` on plans without a monthly limit.
  final int? videoLimit;
  final int accountsUsed;
  final int accountLimit;

  /// From 0 to 1: the videos used this month, or the accounts on plans
  /// without a video limit.
  double get progress {
    final videoLimit = this.videoLimit;
    final (used, limit) = videoLimit == null
        ? (accountsUsed, accountLimit)
        : (videosUsed, videoLimit);
    return limit <= 0 ? 1 : math.min(1, used / limit);
  }

  bool get isVideoLimitReached {
    final videoLimit = this.videoLimit;
    return videoLimit != null && videosUsed >= videoLimit;
  }

  bool get isAccountLimitReached => accountsUsed >= accountLimit;

  @override
  List<Object?> get props => [
    videosUsed,
    videoLimit,
    accountsUsed,
    accountLimit,
  ];
}
