import 'package:flutter/material.dart';

import 'accent_color.dart';

class AppTheme {
  AppTheme._();

  static const Color _gold = Color(0xFFB8945F);

  /// The app's typeface, bundled in the app (see pubspec.yaml `fonts:`).
  static const String fontFamily = 'Rubik';

  static const Map<String, double> _languageFontScale = {
    'he': 1.18,
    'ar': 1.35,
  };

  /// Shortest screen side (logical px) at which titles reach their full size.
  /// Every smaller screen scales titles down in proportion to it.
  static const double _designShortestSide = 1280;

  /// Floor for [titleScaleFor], so titles stay readable from a step back even
  /// on the smallest supported screen.
  static const double _minTitleScale = 0.55;

  /// Shortest screen side (logical px) at which buttons have their base size
  /// (an 800×1280 10" tablet); they grow and shrink with the screen from it.
  static const double _controlDesignSide = 800;
  static const double _minControlScale = 0.85;
  static const double _maxControlScale = 1.3;

  static ThemeData light({
    Locale? locale,
    double titleScale = 1.0,
    double controlScale = 1.0,
    AccentColor accent = AccentColor.fallback,
  }) => _build(
    Brightness.light,
    locale: locale,
    titleScale: titleScale,
    controlScale: controlScale,
    accent: accent,
  );
  static ThemeData dark({
    Locale? locale,
    double titleScale = 1.0,
    double controlScale = 1.0,
    AccentColor accent = AccentColor.fallback,
  }) => _build(
    Brightness.dark,
    locale: locale,
    titleScale: titleScale,
    controlScale: controlScale,
    accent: accent,
  );

  /// The color scheme for [accent]: its primary drives buttons, prices and
  /// highlights; the gold secondary and beige tertiary are the same for all.
  static ColorScheme colorScheme(Brightness brightness, AccentColor accent) =>
      ColorScheme.fromSeed(
        seedColor: accent.seed,
        dynamicSchemeVariant: accent.variant,
        brightness: brightness,
        secondary: _gold,
        tertiary: const Color(0xFFC9B89E),
        onPrimary: brightness == Brightness.light
            ? accent.lightOnPrimary
            : null,
      );

  /// How much to shrink the display/headline (title) sizes for a screen of
  /// [size]: 1.0 on a full-size kiosk, down to [_minTitleScale] on a compact
  /// one (e.g. an 800×1280 10" tablet = 0.625). Body and label text keep their
  /// size — they are already sized for reading at arm's length.
  static double titleScaleFor(Size size) =>
      (size.shortestSide / _designShortestSide).clamp(_minTitleScale, 1.0);

  /// How much to scale the buttons — their height, padding, icon and label —
  /// for a screen of [size]: 1.0 on an 800-wide tablet, up to
  /// [_maxControlScale] on a full-size kiosk (1080 wide = 1.3), down to
  /// [_minControlScale] on a small screen. The label stays in proportion to
  /// the button.
  static double controlScaleFor(Size size) =>
      (size.shortestSide / _controlDesignSide).clamp(
        _minControlScale,
        _maxControlScale,
      );

  static ThemeData _build(
    Brightness brightness, {
    Locale? locale,
    double titleScale = 1.0,
    double controlScale = 1.0,
    AccentColor accent = AccentColor.fallback,
  }) {
    final scheme = colorScheme(brightness, accent);
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
    );

    final scale = _languageFontScale[locale?.languageCode] ?? 1.0;
    // Every text follows the screen as well as the language: titles by
    // [titleScale] (sized for a full-size kiosk, shrinking on smaller
    // screens), the rest — body, labels, the smaller titles — by
    // [controlScale], like the buttons they sit next to.
    final titleSize = scale * titleScale;
    final textSize = scale * controlScale;

    // A fresh ThemeData's textTheme carries no font sizes (Theme.of adds the
    // typography geometry later), and TextStyle.apply can't scale a null
    // size — so merge the geometry in first.
    final sizedBase = base.typography.englishLike.merge(base.textTheme);
    final textTheme = sizedBase
        .apply(fontSizeFactor: controlScale, fontFamily: fontFamily)
        .copyWith(
          displayLarge: TextStyle(
            fontFamily: fontFamily,
            fontSize: 64 * titleSize,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.4,
            color: scheme.onSurface,
            height: 1.05,
          ),
          displayMedium: TextStyle(
            fontFamily: fontFamily,
            fontSize: 48 * titleSize,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.0,
            color: scheme.onSurface,
            height: 1.05,
          ),
          headlineLarge: TextStyle(
            fontFamily: fontFamily,
            fontSize: 36 * titleSize,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.6,
            color: scheme.onSurface,
            height: 1.1,
          ),
          headlineMedium: TextStyle(
            fontFamily: fontFamily,
            fontSize: 28 * titleSize,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
            color: scheme.onSurface,
            height: 1.15,
          ),
          titleLarge: TextStyle(
            fontFamily: fontFamily,
            fontSize: 20 * textSize,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: scheme.onSurface,
          ),
          bodyLarge: TextStyle(
            fontFamily: fontFamily,
            fontSize: 18 * textSize,
            fontWeight: FontWeight.w400,
            color: scheme.onSurface,
            height: 1.5,
          ),
          bodyMedium: TextStyle(
            fontFamily: fontFamily,
            fontSize: 15 * textSize,
            fontWeight: FontWeight.w400,
            color: scheme.onSurface,
            height: 1.5,
          ),
          labelLarge: TextStyle(
            fontFamily: fontFamily,
            fontSize: 17 * textSize,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        );

    // Buttons follow the screen ([controlScale]) and the language: the label
    // keeps its proportion to the button on every screen.
    final buttonSize = Size(0, KioskTokens.touchTargetLarge * controlScale);
    final buttonPadding = EdgeInsets.symmetric(
      horizontal: 32 * controlScale,
      vertical: 20 * controlScale,
    );
    final buttonText = textTheme.labelLarge?.copyWith(fontSize: 24 * textSize);

    return base.copyWith(
      textTheme: textTheme,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          iconSize: 30 * controlScale,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
          ),
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          side: BorderSide(color: scheme.outline, width: 1.5),
          iconSize: 30 * controlScale,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
          ),
          textStyle: buttonText,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        ),
        margin: EdgeInsets.zero,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyLarge?.copyWith(
          color: scheme.onInverseSurface,
        ),
      ),
    );
  }
}

class KioskTokens {
  KioskTokens._();

  static const double touchTargetSmall = 56;
  static const double touchTargetLarge = 80;
  static const double touchTargetHero = 120;

  /// Max width for form/settings content so input rows stay a comfortable
  /// size on large tablets instead of stretching edge-to-edge.
  static const double maxContentWidth = 720;

  static const double radiusSmall = 12;
  static const double radiusMedium = 24;
  static const double radiusLarge = 32;
  static const double radiusXLarge = 48;

  static const double spaceXS = 8;
  static const double spaceS = 16;
  static const double spaceM = 24;
  static const double spaceL = 32;
  static const double spaceXL = 48;
  static const double spaceXXL = 64;

  static const Duration motionFast = Duration(milliseconds: 180);
  static const Duration motionMedium = Duration(milliseconds: 360);
  static const Duration motionSlow = Duration(milliseconds: 600);

  /// The app's mark: on the splash screen and in the home screen's top bar.
  static const IconData brandIcon = Icons.storefront_rounded;

  /// Neutral grey behind an item photo: shows while it loads, around a photo
  /// that doesn't fill its box, and behind the fallback icon when there is
  /// none. Deliberately untinted — the theme's containers carry the seed's
  /// blue, which clashes with product photos.
  static const Color imagePlaceholder = Color(0xFFEEEEEE);

  /// The fallback icon and loading spinner on [imagePlaceholder].
  static const Color imagePlaceholderIcon = Color(0xFF9E9E9E);

  /// Semantic "healthy/connected" green for status indicators (internet,
  /// reader). The theme's `tertiary` is a warm beige, which does not read as a
  /// positive/OK signal, so status greens use this dedicated token instead.
  static const Color statusOnline = Color(0xFF2E7D32);

  /// Semantic "not good / not connected" red for status indicators. Matches the
  /// error red so an offline reader, dropped internet, or failed sync all read
  /// as the same clear "there's a problem" signal.
  static const Color statusOffline = Color(0xFFC62828);
}
