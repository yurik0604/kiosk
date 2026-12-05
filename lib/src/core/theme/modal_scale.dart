import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'app_theme.dart';

/// Proportional sizing for kiosk modals (member lookup, phone entry, …) and
/// dense screen content such as the product cards.
///
/// The fixed design sizes in [KioskTokens] target a full-size kiosk; on a
/// compact screen (e.g. an 800×1280 10" tablet) they made a keypad modal fill
/// nearly the whole display. This scales the modal's geometry by the same
/// screen-size rule the theme uses for titles ([AppTheme.titleScaleFor]), so a
/// modal keeps the same share of the screen on every device.
@immutable
class ModalScale {
  const ModalScale(this.factor);

  /// Scale for the current screen: 1.0 on a full-size kiosk, smaller on
  /// compact ones.
  factory ModalScale.of(BuildContext context) =>
      ModalScale(AppTheme.titleScaleFor(MediaQuery.sizeOf(context)));

  /// Geometry multiplier (sizes, spacing, radii, max widths).
  final double factor;

  /// Text shrinks less than geometry so labels stay readable at arm's length.
  static const double _minTextFactor = 0.75;

  double get _textFactor => math.max(factor, _minTextFactor);

  /// [value] scaled to this screen.
  double call(double value) => value * factor;

  /// A tappable height: scaled, but never below the minimum touch target.
  double touch(double value) =>
      math.max(KioskTokens.touchTargetSmall, value * factor);

  /// A font size scaled to this screen (with the readability floor).
  double font(double size) => size * _textFactor;

  /// [style] with its font size scaled to this screen.
  TextStyle? text(TextStyle? style) {
    final size = style?.fontSize;
    return size == null ? style : style!.copyWith(fontSize: font(size));
  }
}
