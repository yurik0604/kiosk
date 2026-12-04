import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/theme/accent_color.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_preferences.dart';

void main() {
  group('KioskPreferences', () {
    test('reads the main color the dashboard set', () {
      final prefs = KioskPreferences.fromJson({
        'default_language': 'he',
        'main_color': 'black',
      });
      expect(prefs.mainColor, 'black');
      expect(AccentColor.fromName(prefs.mainColor), AccentColor.black);
      expect(prefs.toJson(), {'default_language': 'he', 'main_color': 'black'});
    });

    test('no main color from an older backend leaves the device its own', () {
      for (final json in <Map<String, dynamic>>[
        {'default_language': 'he'},
        {'default_language': 'he', 'main_color': ''},
        {'default_language': 'he', 'main_color': null},
      ]) {
        final prefs = KioskPreferences.fromJson(json);
        expect(prefs.mainColor, isNull, reason: '$json');
        expect(prefs.toJson(), {'default_language': 'he'});
      }
    });

    test('offers the languages the dashboard set, in the app order', () {
      final prefs = KioskPreferences.fromJson({
        'default_language': 'he',
        'languages': ['ru', 'he'],
      });
      expect(prefs.shownLanguages, ['he', 'ru']);
      expect(
        prefs.toJson(),
        {'default_language': 'he', 'languages': ['ru', 'he']},
      );
    });

    test('always offers the default language, and drops unknown codes', () {
      final prefs = KioskPreferences.fromJson({
        'default_language': 'ar',
        'languages': ['en', 'fr'],
      });
      expect(prefs.shownLanguages, ['en', 'ar']);
    });

    test('no list from an older backend offers every language', () {
      final prefs = KioskPreferences.fromJson({'default_language': 'he'});
      expect(prefs.languages, isNull);
      expect(prefs.shownLanguages, KioskPreferences.supportedLanguages);
    });

    test('two preferences with the same languages are equal', () {
      KioskPreferences parse() => KioskPreferences.fromJson({
        'default_language': 'he',
        'languages': ['en', 'he'],
      });
      expect(parse(), parse());
      expect(parse().hashCode, parse().hashCode);
    });

    test('an unknown color falls back to blue', () {
      expect(AccentColor.fromName('pink'), AccentColor.blue);
    });

    test('a cached kiosk keeps its main color across a restart', () {
      final kiosk = Kiosk.fromJson({
        'id': 1,
        'name': 'kiosk1',
        'preferences': {'default_language': 'en', 'main_color': 'black'},
      });
      final restored = Kiosk.fromJson(kiosk.toJson());
      expect(restored.preferences.mainColor, 'black');
      expect(restored.preferences, kiosk.preferences);
    });
  });
}
