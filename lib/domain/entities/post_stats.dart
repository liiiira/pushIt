import 'package:equatable/equatable.dart';

final class PostStats extends Equatable {
  const new({
    required this.views,
    required this.likes,
    required this.comments,
    required this.refreshedAt,
  });

  /// `null` where the platform counts none (`givesViews`).
  final int? views;
  final int likes;
  final int comments;
  final DateTime refreshedAt;

  /// The sum of both, refreshed at the later of the two times. Views stay
  /// `null` when neither has any.
  PostStats operator +(PostStats other) => PostStats(
    views: switch ((views, other.views)) {
      (null, final other) => other,
      (final own, null) => own,
      (final own?, final other?) => own + other,
    },
    likes: likes + other.likes,
    comments: comments + other.comments,
    refreshedAt: refreshedAt.isAfter(other.refreshedAt)
        ? refreshedAt
        : other.refreshedAt,
  );

  PostStats copyWith({
    int? Function()? views,
    int? likes,
    int? comments,
    DateTime? refreshedAt,
  }) => PostStats(
    views: views != null ? views() : this.views,
    likes: likes ?? this.likes,
    comments: comments ?? this.comments,
    refreshedAt: refreshedAt ?? this.refreshedAt,
  );

  @override
  List<Object?> get props => [views, likes, comments, refreshedAt];
}
