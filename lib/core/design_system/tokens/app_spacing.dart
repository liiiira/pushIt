import 'package:flutter/painting.dart';

/// The spacing scale (docs/DESIGN_TOKENS.md), in dp.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 40;

  /// Left and right margin of every screen.
  static const double screenMargin = xl;

  /// Inner padding of cards.
  static const double cardPadding = md;

  /// Padding of a page's scrolling body: the screen margin at the sides, `md`
  /// under the top bar and `xl` after the last item.
  static const EdgeInsets pageBody = EdgeInsets.fromLTRB(
    screenMargin,
    md,
    screenMargin,
    xl,
  );
}
