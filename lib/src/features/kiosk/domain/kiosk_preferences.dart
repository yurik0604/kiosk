/// Device-level preferences carried on a [Kiosk] (`preferences`).
///
/// Mirrors the backend `preferences` JSON blob. Today it only carries the
/// kiosk's default UI language, e.g. `{"default_language": "he"}`, but it is
/// modelled as a first-class object so more preferences can be folded in
/// without reworking the [Kiosk] shape.
///
/// The default language is applied on every app init/restart (see
/// `KioskController.initialize`); a shopper's manual language switch overrides
/// it only until the next restart, at which point the server default is
/// re-applied.
class KioskPreferences {
  const KioskPreferences({
    this.defaultLanguage = defaultLanguageFallback,
  });

  /// Language code used when the kiosk hasn't specified one (matches the app's
  /// base locale).
  static const String defaultLanguageFallback = 'en';

  /// Supported language codes the kiosk may set as its default. Kept in sync
  /// with `supportedAppLocales`; an unknown/empty value falls back to
  /// [defaultLanguageFallback].
  static const List<String> supportedLanguages = ['en', 'he', 'ar', 'ru'];

  /// Two-letter language code the app should start in on each boot, e.g. `he`.
  final String defaultLanguage;

  /// The default language constrained to a value the app actually supports.
  /// Falls back to [defaultLanguageFallback] for unknown/blank codes.
  String get effectiveDefaultLanguage =>
      supportedLanguages.contains(defaultLanguage)
          ? defaultLanguage
          : defaultLanguageFallback;

  factory KioskPreferences.fromJson(Map<String, dynamic> json) {
    final lang = (json['default_language'] as String?)?.trim();
    return KioskPreferences(
      defaultLanguage:
          (lang == null || lang.isEmpty) ? defaultLanguageFallback : lang,
    );
  }

  Map<String, dynamic> toJson() => {
        'default_language': defaultLanguage,
      };

  KioskPreferences copyWith({String? defaultLanguage}) {
    return KioskPreferences(
      defaultLanguage: defaultLanguage ?? this.defaultLanguage,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KioskPreferences && other.defaultLanguage == defaultLanguage;

  @override
  int get hashCode => defaultLanguage.hashCode;
}
