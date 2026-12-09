import 'package:flutter/widgets.dart';

/// Scales the whole UI up uniformly on screens bigger than the one it was
/// designed on, so a 13" or 21" kiosk shows exactly the 10" tablet layout —
/// just larger — instead of the tablet's fixed-size dialogs, cards and fonts
/// floating in extra space.
///
/// It does in Flutter what Android's screen density does natively: [child]
/// lays out against a screen of [designShortestSide] logical px on its
/// shortest side (its [MediaQuery] reports that size) and is then painted —
/// and hit-tested — scaled up to the real screen. Screens at or below the
/// design size are left alone; the theme's own scaling handles those.
///
/// Keep platform views (camera previews, web views) out of the app while this
/// is in use: they don't render correctly inside a scaled subtree.
class UiScale extends StatelessWidget {
  const UiScale({super.key, required this.child});

  /// Shortest side (logical px) of the design screen: the 800×1280 10" tablet.
  static const double designShortestSide = 800;

  /// Upper bound, so a very large display shows more room rather than a
  /// giant tablet.
  static const double maxFactor = 2.0;

  final Widget child;

  /// The scale for a screen of [size]: 1.0 up to the design size, then in
  /// proportion to it, up to [maxFactor].
  static double factorFor(Size size) =>
      (size.shortestSide / designShortestSide).clamp(1.0, maxFactor);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final factor = factorFor(media.size);
    if (factor == 1.0) return child;

    return MediaQuery(
      data: media.copyWith(
        size: media.size / factor,
        // Images then decode at the real screen's resolution.
        devicePixelRatio: media.devicePixelRatio * factor,
        padding: media.padding / factor,
        viewPadding: media.viewPadding / factor,
        viewInsets: media.viewInsets / factor,
        systemGestureInsets: media.systemGestureInsets / factor,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        // Filled exactly, so the alignment only fixes the origin; it needs no
        // text direction, unlike AlignmentDirectional.
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(size: media.size / factor, child: child),
      ),
    );
  }
}
