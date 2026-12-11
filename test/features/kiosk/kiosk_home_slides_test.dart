import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_home_slides.dart';

void main() {
  const a = 'https://images.guyde.org/acme/main/home/a.jpg';
  const b = 'https://images.guyde.org/acme/main/home/b.webp';

  group('KioskHomeSlides.fromJson', () {
    test('reads the photos in order', () {
      final slides = KioskHomeSlides.fromJson({
        'enabled': true,
        'items': [
          {'image_url': b},
          {'image_url': ' $a '},
        ],
        'source': 'group',
      });
      expect(slides.enabled, isTrue);
      expect(slides.shown, [Uri.parse(b), Uri.parse(a)]);
    });

    test('switched off shows none, but keeps its photos', () {
      final slides = KioskHomeSlides.fromJson({
        'enabled': false,
        'items': [
          {'image_url': a},
        ],
      });
      expect(slides.items, [Uri.parse(a)]);
      expect(slides.shown, isEmpty);
    });

    test('skips entries that are not http(s) photo URLs', () {
      final slides = KioskHomeSlides.fromJson({
        'enabled': true,
        'items': [
          null,
          'a.jpg',
          {'image_url': 42},
          {'image_url': 'ftp://x.example/a.jpg'},
          {'image_url': 'not a url'},
          {'image_url': a},
        ],
      });
      expect(slides.shown, [Uri.parse(a)]);
    });

    test('round-trips through toJson', () {
      final slides = KioskHomeSlides(enabled: true, items: [Uri.parse(a)]);
      expect(KioskHomeSlides.fromJson(slides.toJson()), slides);
    });
  });

  group('Kiosk', () {
    Map<String, dynamic> json([Map<String, dynamic> extra = const {}]) => {
      'id': 3,
      'access_code': '1234',
      ...extra,
    };

    test('reads effective_home_slides, and keeps it through the cache', () {
      final kiosk = Kiosk.fromJson(
        json({
          'effective_home_slides': {
            'enabled': true,
            'items': [
              {'image_url': a},
            ],
            'source': 'kiosk',
          },
        }),
      );
      expect(kiosk.homeSlides.shown, [Uri.parse(a)]);
      expect(Kiosk.fromJson(kiosk.toJson()).homeSlides, kiosk.homeSlides);
    });

    test('an older backend without the setting shows no photos', () {
      expect(Kiosk.fromJson(json()).homeSlides, KioskHomeSlides.none);
    });
  });
}
