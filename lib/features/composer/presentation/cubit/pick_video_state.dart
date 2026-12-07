part of 'pick_video_cubit.dart';

enum PickVideoTab { gallery, drafts }

final class PickVideoState extends Equatable {
  const new({
    this.tab = PickVideoTab.gallery,
    this.isPicking = false,
    this.picked,
    this.failure,
  });

  final PickVideoTab tab;

  /// The photo picker is open.
  final bool isPicking;

  /// The video the creator chose, until the view has started its upload.
  final GalleryItem? picked;
  final AppFailure? failure;

  PickVideoState copyWith({
    PickVideoTab? tab,
    bool? isPicking,
    GalleryItem? Function()? picked,
    AppFailure? Function()? failure,
  }) => PickVideoState(
    tab: tab ?? this.tab,
    isPicking: isPicking ?? this.isPicking,
    picked: picked != null ? picked() : this.picked,
    failure: failure != null ? failure() : this.failure,
  );

  @override
  List<Object?> get props => [tab, isPicking, picked, failure];
}
