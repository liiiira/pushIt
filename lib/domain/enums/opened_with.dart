/// How assisted posting opened the platform (G2).
enum OpenedWith {
  /// The platform's app, with the video kept on this phone.
  app,

  /// Android's share menu, with that video: no app of the platform here.
  shareSheet,

  /// The platform's home, without the video: the creator picks it from the
  /// gallery.
  platformHome,
}
