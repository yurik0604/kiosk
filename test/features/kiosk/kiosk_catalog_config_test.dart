import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_catalog_config.dart';

void main() {
  const kioskBagJson = {
    'source': 'kiosk',
    'barcode': ' BAG-L ',
    'name': ' Large paper bag ',
    'description': 'Reinforced handles',
    'price': 0.5,
    'image_url': 'https://cdn.example/bag.png',
    'model': 'BAG-L',
  };

  group('KioskBagsConfig.fromJson', () {
    test('reads catalog and kiosk bags in their order', () {
      final bags = KioskBagsConfig.fromJson({
        'enabled': true,
        'items': [
          {'source': 'catalog', 'barcode': '7290012345678'},
          kioskBagJson,
        ],
      });

      expect(bags.enabled, isTrue);
      expect(bags.items, [
        const KioskBagConfig.catalog('7290012345678'),
        const KioskBagConfig(
          source: KioskBagSource.kiosk,
          barcode: 'BAG-L',
          name: 'Large paper bag',
          description: 'Reinforced handles',
          price: 0.5,
          imageUrl: 'https://cdn.example/bag.png',
          model: 'BAG-L',
        ),
      ]);
      expect(bags.offered, bags.items);
    });

    test('reads a kiosk bag\'s English name, trimmed; missing is empty', () {
      final bags = KioskBagsConfig.fromJson({
        'enabled': true,
        'items': [
          {...kioskBagJson, 'barcode': 'A', 'name_en': ' Large bag '},
          {...kioskBagJson, 'barcode': 'B'},
          {'source': 'catalog', 'barcode': 'C', 'name_en': 'ignored'},
        ],
      });
      expect(bags.items.map((b) => b.nameEn), ['Large bag', '', '']);
      expect(bags.items.first.toJson()['name_en'], 'Large bag');
      expect(bags.items.last.toJson().containsKey('name_en'), isFalse);
    });

    test('a whole-number price is read as a double', () {
      final bags = KioskBagsConfig.fromJson({
        'enabled': true,
        'items': [
          {...kioskBagJson, 'price': 2},
        ],
      });
      expect(bags.items.single.price, 2.0);
    });

    test('offers nothing while switched off, but keeps the list', () {
      final bags = KioskBagsConfig.fromJson({
        'enabled': false,
        'items': [
          {'source': 'catalog', 'barcode': '123'},
        ],
      });
      expect(bags.items, hasLength(1));
      expect(bags.offered, isEmpty);
    });

    test('drops entries that cannot describe a sellable bag', () {
      final bags = KioskBagsConfig.fromJson({
        'enabled': true,
        'items': [
          'not a map',
          {'source': 'shelf', 'barcode': '1'},
          {'source': 'catalog', 'barcode': '  '},
          {...kioskBagJson, 'name': ''},
          {...kioskBagJson, 'price': '0.50'},
          {...kioskBagJson, 'price': -1},
          {'source': 'catalog', 'barcode': 'OK'},
        ],
      });
      expect(bags.items, [const KioskBagConfig.catalog('OK')]);
    });

    test('a missing or malformed blob offers no bags', () {
      expect(KioskBagsConfig.fromJson(null), KioskBagsConfig.none);
      expect(KioskBagsConfig.fromJson('bags'), KioskBagsConfig.none);
      expect(KioskBagsConfig.fromJson({'enabled': 'yes'}).offered, isEmpty);
    });
  });

  group('KioskCatalogConfig', () {
    test('keeps every key of the blob for the kiosk cache', () {
      final json = {
        'bags': {
          'enabled': true,
          'items': [
            {'source': 'catalog', 'barcode': '1'},
          ],
        },
        'other': {'x': 1},
      };
      final config = KioskCatalogConfig.fromJson(json);
      expect(config.toJson(), json);
      expect(KioskCatalogConfig.fromJson(config.toJson()), config);
    });

    test('the kiosk offers its effective bags (group or override)', () {
      final kiosk = Kiosk.fromJson({
        'id': 3,
        'catalog_config': {
          'bags': {'enabled': false, 'items': <Object>[]},
        },
        'effective_bags': {
          'enabled': true,
          'items': [
            {'source': 'catalog', 'barcode': 'GROUP-BAG'},
          ],
          'source': 'group',
        },
      });
      expect(kiosk.bags.offered, [const KioskBagConfig.catalog('GROUP-BAG')]);
      expect(Kiosk.fromJson(kiosk.toJson()).bags, kiosk.bags);
    });

    test('without effective_bags (older backend) the kiosk\'s own apply', () {
      final kiosk = Kiosk.fromJson({
        'id': 3,
        'catalog_config': {
          'bags': {
            'enabled': true,
            'items': [
              {'source': 'catalog', 'barcode': 'OWN'},
            ],
          },
        },
      });
      expect(kiosk.bags.offered, [const KioskBagConfig.catalog('OWN')]);
      expect(Kiosk.fromJson({'id': 3}).bags.offered, isEmpty);
    });

    test('a kiosk whose bags change is a different kiosk', () {
      Kiosk kiosk(Map<String, dynamic> catalogConfig) =>
          Kiosk.fromJson({'id': 3, 'catalog_config': catalogConfig});
      final off = kiosk({
        'bags': {'enabled': false, 'items': <Object>[]},
      });
      final on = kiosk({
        'bags': {
          'enabled': true,
          'items': [
            {'source': 'catalog', 'barcode': '1'},
          ],
        },
      });
      expect(on == off, isFalse);
      expect(Kiosk.fromJson(on.toJson()), on);
      expect(
        Kiosk.fromJson(on.toJson()).catalogConfig.bags.offered,
        hasLength(1),
      );
    });
  });
}
