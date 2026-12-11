import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's UI language. Two layers: the kiosk's default (the server's
/// `default_language`, or what staff set in Preferences) and a shopper's own
/// pick on the home screen, which lasts for their visit only — see
/// [resetToDefault].
class LocaleController extends Notifier<Locale> {
  Locale _default = const Locale('en');

  @override
  Locale build() => _default;

  /// The kiosk's default language, which every new shopper starts in.
  Locale get defaultLocale => _default;

  /// A shopper picked a language on the home screen's switcher: it applies
  /// until their visit ends ([resetToDefault]).
  void setLocale(Locale locale) {
    state = locale;
  }

  /// Makes [languageCode] the kiosk's default language and switches to it: the
  /// server's `default_language` on init/restart, or staff choosing one in
  /// Preferences (until the next restart re-applies the server's).
  ///
  /// Unknown/unsupported codes are ignored so the app keeps its current
  /// locale rather than falling back to a blank one.
  void applyDefaultLanguage(String languageCode) {
    for (final locale in supportedAppLocales) {
      if (locale.languageCode == languageCode) {
        _default = locale;
        state = locale;
        return;
      }
    }
  }

  /// Back to the kiosk's default language, for the next shopper: a visit has
  /// ended, or the home screen sat untouched after a shopper switched.
  void resetToDefault() {
    state = _default;
  }
}

final localeControllerProvider = NotifierProvider<LocaleController, Locale>(
  LocaleController.new,
);

const supportedAppLocales = [
  Locale('en'),
  Locale('he'),
  Locale('ar'),
  Locale('ru'),
];
