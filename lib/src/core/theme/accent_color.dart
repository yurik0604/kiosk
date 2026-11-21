import 'package:flutter/material.dart';

/// The app's primary (main) color, chosen in Appearance. Drives buttons,
/// prices, highlights and the tint of the whole Material color scheme.
enum AccentColor {
  /// The original look: a deep navy seed, which Material turns into a
  /// muted blue primary with lightly blue-tinted surfaces.
  blue(
    seed: Color(0xFF1A1F2E),
    variant: DynamicSchemeVariant.tonalSpot,
    swatch: Color(0xFF495D92),
  ),

  /// True black primary on neutral grey surfaces (Material's monochrome
  /// scheme), with pure white text on it.
  black(
    seed: Color(0xFF000000),
    variant: DynamicSchemeVariant.monochrome,
    swatch: Color(0xFF000000),
    lightOnPrimary: Color(0xFFFFFFFF),
  );

  const AccentColor({
    required this.seed,
    required this.variant,
    required this.swatch,
    this.lightOnPrimary,
  });

  /// The color the scheme is generated from.
  final Color seed;

  /// How Material derives the scheme from [seed].
  final DynamicSchemeVariant variant;

  /// The primary the light scheme ends up with, for the color picker's dot.
  final Color swatch;

  /// Overrides the light scheme's text-on-primary color; null keeps
  /// Material's.
  final Color? lightOnPrimary;

  /// The default when nothing (or something unknown) is stored.
  static const AccentColor fallback = AccentColor.blue;

  /// Parses a stored [name]; [fallback] when it is missing or unknown.
  static AccentColor fromName(String? name) => AccentColor.values.firstWhere(
    (c) => c.name == name,
    orElse: () => fallback,
  );
}
