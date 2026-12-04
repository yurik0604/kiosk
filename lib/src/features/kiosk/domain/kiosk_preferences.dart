import 'package:flutter/foundation.dart' show listEquals;

/// Device-level preferences carried on a [Kiosk] (`preferences`).
///
/// Mirrors the backend `preferences` JSON blob: the kiosk's default UI
/// language, the languages it offers shoppers and its main color, e.g.
/// `{"default_language": "he", "languages": ["en", "he"], "main_color": "blue"}`.
///
/// The default language is applied on every app init/restart (see
/// `KioskController.initialize`); a shopper's manual language switch overrides
/// it only until the next restart, at which point the server default is
/// re-applied. The main color works the same way: applied with the kiosk's
/// settings, while a change in the device's Appearance lasts until then.
class KioskPreferences {
  const KioskPreferences({
    this.defaultLanguage = defaultLanguageFallback,
    this.languages,
    this.mainColor,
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

  /// The languages the dashboard lets shoppers switch between; null when the
  /// backend sent none (an older one), which offers every supported language.
  final List<String>? languages;

  /// What the language switcher offers: [languages] the app supports plus the
  /// default language, in [supportedLanguages] order. Every supported language
  /// when the backend sent no list (an older one).
  List<String> get shownLanguages {
    final languages = this.languages;
    if (languages == null) return supportedLanguages;
    final wanted = {...languages, effectiveDefaultLanguage};
    return [
      for (final code in supportedLanguages)
        if (wanted.contains(code)) code,
    ];
  }

  /// The app's main color as the dashboard set it (an `AccentColor` name, e.g.
  /// `black`); null when the backend sent none, so the device keeps its own.
  final String? mainColor;

  /// The default language constrained to a value the app actually supports.
  /// Falls back to [defaultLanguageFallback] for unknown/blank codes.
  String get effectiveDefaultLanguage =>
      supportedLanguages.contains(defaultLanguage)
          ? defaultLanguage
          : defaultLanguageFallback;

  factory KioskPreferences.fromJson(Map<String, dynamic> json) {
    final lang = (json['default_language'] as String?)?.trim();
    final color = (json['main_color'] as String?)?.trim();
    final languages = json['languages'];
    return KioskPreferences(
      defaultLanguage:
          (lang == null || lang.isEmpty) ? defaultLanguageFallback : lang,
      languages: languages is List
          ? languages.whereType<String>().map((l) => l.trim()).toList()
          : null,
      mainColor: (color == null || color.isEmpty) ? null : color,
    );
  }

  Map<String, dynamic> toJson() => {
        'default_language': defaultLanguage,
        'languages': ?languages,
        'main_color': ?mainColor,
      };

  KioskPreferences copyWith({
    String? defaultLanguage,
    List<String>? languages,
    String? mainColor,
  }) {
    return KioskPreferences(
      defaultLanguage: defaultLanguage ?? this.defaultLanguage,
      languages: languages ?? this.languages,
      mainColor: mainColor ?? this.mainColor,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KioskPreferences &&
      other.defaultLanguage == defaultLanguage &&
      listEquals(other.languages, languages) &&
      other.mainColor == mainColor;

  @override
  int get hashCode => Object.hash(
    defaultLanguage,
    languages == null ? null : Object.hashAll(languages!),
    mainColor,
  );
}
