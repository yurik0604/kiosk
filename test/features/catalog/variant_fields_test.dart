import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item_display.dart';
import 'package:kiosk/src/features/catalog/domain/variant_fields.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';

CatalogItem _item(Map<String, String> attrs) => CatalogItem.create(
  barcode: '1',
  barcode1: '',
  barcode2: '',
  barcode3: '',
  name: 'Item',
  description: '',
  price: 1,
  imgUrl: '',
  lastUpdateDate: DateTime(2026),
  attrs: attrs,
);

const _hebrew = VariantFields(
  color: VariantField(name: 'תאור צבע', code: 'קוד צבע'),
  size: VariantField(name: 'מידה'),
);

void main() {
  group('VariantFields.fromJson', () {
    test('parses both roles', () {
      final fields = VariantFields.fromJson({
        'color': {'name': 'תאור צבע', 'code': 'קוד צבע'},
        'size': {'name': 'מידה', 'code': null},
      });
      expect(fields, _hebrew);
      expect(fields.keys, {'תאור צבע', 'קוד צבע', 'מידה'});
    });

    test('absent, null or not an object is none', () {
      expect(VariantFields.fromJson(null), VariantFields.none);
      expect(VariantFields.fromJson(const {}), VariantFields.none);
      expect(VariantFields.fromJson('color'), VariantFields.none);
      expect(VariantFields.fromJson(const ['color']), VariantFields.none);
      expect(VariantFields.none.isEmpty, isTrue);
      expect(VariantFields.none.toJson(), isNull);
    });

    test('a role may be left out or null', () {
      final onlySize = VariantFields.fromJson({
        'color': null,
        'size': {'code': 'size_code'},
      });
      expect(onlySize.color, isNull);
      expect(onlySize.size, const VariantField(code: 'size_code'));
    });

    test('ignores junk keys, empty roles and unknown roles', () {
      final fields = VariantFields.fromJson({
        'color': {'name': '  ', 'code': 7},
        'size': {'name': ' מידה ', 'code': ''},
        'material': {'name': 'בד'},
      });
      expect(fields.color, isNull, reason: 'no usable key: not configured');
      expect(fields.size, const VariantField(name: 'מידה'));
      expect(VariantFields.fromJson({'color': 'צבע'}), VariantFields.none);
    });

    test('round-trips through toJson', () {
      expect(VariantFields.fromJson(_hebrew.toJson()), _hebrew);
      expect(_hebrew.toJson(), {
        'color': {'name': 'תאור צבע', 'code': 'קוד צבע'},
        'size': {'name': 'מידה', 'code': null},
      });
    });
  });

  group('the kiosk', () {
    Map<String, dynamic> kioskJson([Object? variantFields]) => {
      'id': 3,
      'name': 'kiosk5',
      'slug': 'kiosk5',
      'access_code': '5555',
      'variant_fields': ?variantFields,
    };

    test('reads variant_fields from /kiosks/me and keeps it in its cache', () {
      final kiosk = Kiosk.fromJson(kioskJson(_hebrew.toJson()));
      expect(kiosk.variantFields, _hebrew);
      // The cached copy (toJson → fromJson) restores it offline.
      expect(Kiosk.fromJson(kiosk.toJson()).variantFields, _hebrew);
      expect(Kiosk.fromJson(kiosk.toJson()), kiosk);
    });

    test('an older backend (no variant_fields) or null: none', () {
      expect(Kiosk.fromJson(kioskJson()).variantFields, VariantFields.none);
      final kiosk = Kiosk.fromJson({...kioskJson(), 'variant_fields': null});
      expect(kiosk.variantFields, VariantFields.none);
      expect(Kiosk.fromJson(kiosk.toJson()).variantFields, VariantFields.none);
    });

    test('a change of variant_fields is a change of the kiosk', () {
      const base = Kiosk(
        id: 1,
        name: 'k',
        slug: 'k',
        description: '',
        accessCode: '1234',
        rfidConfig: KioskRfidConfig(),
      );
      expect(base.copyWith(variantFields: _hebrew), isNot(base));
      expect(base.copyWith(variantFields: _hebrew).variantFields, _hebrew);
    });
  });

  group('size and colour as shown', () {
    final hebrewItem = _item({
      'קוד צבע': 'D3',
      'תאור צבע': 'חלב',
      'מידה': '12',
    });

    test('the name wins over the code', () {
      expect(hebrewItem.colorText(_hebrew), 'חלב');
      expect(hebrewItem.sizeText(_hebrew), '12');
      expect(hebrewItem.variantLabel(_hebrew), '12 · חלב');
    });

    test('an empty name shows the code', () {
      final item = _item({'קוד צבע': ' D3 ', 'תאור צבע': '  '});
      expect(item.colorText(_hebrew), 'D3');
      expect(_item({'קוד צבע': 'D3'}).colorText(_hebrew), 'D3');
    });

    test('a colour drops its leading numeric code', () {
      expect(_item({'תאור צבע': '002 שחור'}).colorText(_hebrew), 'שחור');
      expect(_item({'תאור צבע': ' 002  Black '}).colorText(_hebrew), 'Black');
      // Only a number followed by a word is a code prefix.
      expect(_item({'תאור צבע': '002'}).colorText(_hebrew), '002');
    });

    test('a size keeps only its leading number', () {
      String size(String value) => _item({'מידה': value}).sizeText(_hebrew);
      expect(size('42 EU'), '42');
      expect(size('42.5 EU'), '42.5');
      expect(size('42,5 EU'), '42,5');
      expect(size(' 3 XL '), '3');
      // Anything else as it is.
      expect(size('M'), 'M');
      expect(size('XL'), 'XL');
      expect(size('6-12M'), '6-12M');
      expect(size('42'), '42');
      expect(size('42 44'), '42 44', reason: 'no word after the number');
    });

    test('a size from its code is shown as is', () {
      const byCode = VariantFields(
        size: VariantField(name: 'מידה', code: 'קוד מידה'),
      );
      expect(_item({'קוד מידה': ' 42 EU '}).sizeText(byCode), '42 EU');
      expect(_item({'מידה': ' ', 'קוד מידה': 'M'}).sizeText(byCode), 'M');
    });

    test('configured but both empty: nothing, no fallback to other keys', () {
      final item = _item({'color': 'red', 'size': 'L', 'קוד צבע': ''});
      expect(item.colorText(_hebrew), '');
      expect(item.sizeText(_hebrew), '');
      expect(item.variantLabel(_hebrew), '');
    });

    test('not configured: no colour or size, whatever the attrs hold', () {
      final item = _item({'color': 'red', 'size': 'L', 'תאור צבע': 'חלב'});
      expect(item.colorText(VariantFields.none), '');
      expect(item.sizeText(VariantFields.none), '');
      expect(item.variantLabel(VariantFields.none), '');
      expect(_item(const {}).variantLabel(VariantFields.none), '');
    });

    test('each role on its own: one configured, the other not', () {
      const onlyColor = VariantFields(
        color: VariantField(name: 'תאור צבע', code: 'קוד צבע'),
      );
      final item = _item({'תאור צבע': 'חלב', 'color': 'red', 'size': 'L'});
      expect(item.colorText(onlyColor), 'חלב');
      expect(item.sizeText(onlyColor), '', reason: 'no fallback to `size`');
      expect(item.variantLabel(onlyColor), 'חלב');
    });
  });

  group('colour swatches', () {
    final colorJson = {
      'name': 'תאור צבע',
      'code': 'קוד צבע',
      'swatches': {
        'D3': {'color': '#f2ede1', 'name': 'חלב'},
        '002': {'color': '#1A1A1A', 'name': '002 שחור'},
        'NV': {'color': '#1f2a44'},
        'BAD': {'color': 'red', 'name': 'אדום'},
        'SHORT': {'color': '#fff'},
        ' ': {'color': '#ffffff'},
        'NULL': null,
      },
    };
    final fields = VariantFields.fromJson({'color': colorJson});

    test('parses valid entries, normalised, and skips the rest', () {
      final swatches = fields.color!.swatches;
      expect(swatches.keys, ['D3', '002', 'NV']);
      expect(
        swatches['D3'],
        const VariantSwatch(color: '#f2ede1', name: 'חלב'),
      );
      expect(swatches['002']!.color, '#1a1a1a', reason: 'lower-cased');
      expect(swatches['NV'], const VariantSwatch(color: '#1f2a44'));
    });

    test('absent, null or empty: no table', () {
      for (final raw in [
        null,
        const {},
        'D3',
        const ['D3'],
      ]) {
        final parsed = VariantFields.fromJson({
          'color': {'name': 'צבע', 'swatches': raw},
        });
        expect(parsed.color!.swatches, isEmpty);
        expect(parsed.color!.toJson().containsKey('swatches'), isFalse);
      }
    });

    test('only the colour role has one', () {
      final parsed = VariantFields.fromJson({'size': colorJson});
      expect(parsed.size!.swatches, isEmpty);
    });

    test('survives the cached-kiosk round trip and is part of ==', () {
      expect(VariantFields.fromJson(fields.toJson()), fields);
      final kiosk = Kiosk.fromJson({
        'id': 3,
        'access_code': '5555',
        'variant_fields': fields.toJson(),
      });
      expect(Kiosk.fromJson(kiosk.toJson()).variantFields, fields);
      expect(
        fields,
        isNot(
          VariantFields.fromJson({
            'color': {'name': 'תאור צבע', 'code': 'קוד צבע'},
          }),
        ),
      );
      expect(VariantFields.fromJson(fields.toJson()).hashCode, fields.hashCode);
    });

    test('by code', () {
      final item = _item({'קוד צבע': ' D3 ', 'תאור צבע': 'משהו אחר'});
      expect(item.colorSwatchHex(fields), '#f2ede1');
    });

    test('by name: code prefix dropped, case-insensitive', () {
      expect(
        _item({'תאור צבע': 'שחור', 'קוד צבע': 'X9'}).colorSwatchHex(fields),
        '#1a1a1a',
        reason: 'the entry name "002 שחור" without its code',
      );
      expect(
        _item({'תאור צבע': '017 שחור'}).colorSwatchHex(fields),
        '#1a1a1a',
        reason: 'the item name without its code',
      );
      const latin = VariantFields(
        color: VariantField(
          name: 'color_desc',
          swatches: {'01': VariantSwatch(color: '#000000', name: '01 Black')},
        ),
      );
      expect(_item({'color_desc': ' black '}).colorSwatchHex(latin), '#000000');
    });

    test('a key hit by name (a role without a code field)', () {
      const byName = VariantFields(
        color: VariantField(
          name: 'תאור צבע',
          swatches: {
            '002 שחור': VariantSwatch(color: '#1a1a1a'),
            'Navy': VariantSwatch(color: '#1f2a44'),
          },
        ),
      );
      expect(_item({'תאור צבע': '002 שחור'}).colorSwatchHex(byName), '#1a1a1a');
      expect(_item({'תאור צבע': 'NAVY'}).colorSwatchHex(byName), '#1f2a44');
    });

    test('the first matching entry wins', () {
      const twice = VariantFields(
        color: VariantField(
          name: 'c',
          swatches: {
            'A': VariantSwatch(color: '#111111', name: 'Red'),
            'B': VariantSwatch(color: '#222222', name: 'red'),
          },
        ),
      );
      expect(_item({'c': 'RED'}).colorSwatchHex(twice), '#111111');
    });

    test('no match: the item\'s colorHex', () {
      final item = _item({
        'קוד צבע': 'ZZ',
        'תאור צבע': 'ורוד',
        'colorHex': '#FF00FF',
      });
      expect(item.colorSwatchHex(fields), '#FF00FF');
      expect(_item({'קוד צבע': 'ZZ'}).colorSwatchHex(fields), '');
    });

    test('not configured: the item\'s colorHex', () {
      final item = _item({'קוד צבע': 'D3', 'colorHex': '#00FF00'});
      expect(item.colorSwatchHex(VariantFields.none), '#00FF00');
      expect(item.colorSwatchHex(_hebrew), '#00FF00', reason: 'no table');
    });
  });
}
