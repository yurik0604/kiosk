import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LocaleController extends Notifier<Locale> {
  @override
  Locale build() => const Locale('en');

  /// A shopper manually picked a language (via the on-screen switcher). This
  /// override lasts only for the running app session — the next init/restart
  /// re-applies the kiosk's server default (see [applyDefaultLanguage]).
  void setLocale(Locale locale) {
    state = locale;
  }

  /// Apply the kiosk's default UI language on init/restart.
  ///
  /// [languageCode] is a two-letter code from the kiosk `preferences`
  /// (`default_language`). Unknown/unsupported codes are ignored so the app
  /// keeps its current locale rather than falling back to a blank one.
  void applyDefaultLanguage(String languageCode) {
    final match = supportedAppLocales.firstWhere(
      (l) => l.languageCode == languageCode,
      orElse: () => state,
    );
    if (match.languageCode != state.languageCode) {
      state = match;
    }
  }
}

final localeControllerProvider =
    NotifierProvider<LocaleController, Locale>(LocaleController.new);

const supportedAppLocales = [
  Locale('en'),
  Locale('he'),
  Locale('ar'),
  Locale('ru'),
];
