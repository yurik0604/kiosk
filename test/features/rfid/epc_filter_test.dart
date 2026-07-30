import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/rfid/domain/epc_filter.dart';

void main() {
  group('EpcFilter.tryParse', () {
    test('empty / null / whitespace → null (no filter)', () {
      expect(EpcFilter.tryParse(null), isNull);
      expect(EpcFilter.tryParse(''), isNull);
      expect(EpcFilter.tryParse('   '), isNull);
    });

    test('bare hex uses the default EPC-data offset (32)', () {
      final f = EpcFilter.tryParse('30');
      expect(f, isNotNull);
      expect(f!.bitOffset, EpcFilter.defaultBitOffset);
      expect(f.pattern, '30');
      expect(f.bitLength, 8);
    });

    test('offset:hex sets a custom bit offset', () {
      final f = EpcFilter.tryParse('48:0614141');
      expect(f!.bitOffset, 48);
      expect(f.pattern, '0614141');
      expect(f.bitLength, 28);
    });

    test('accepts the 0x prefix (bare form) and uppercases', () {
      final f = EpcFilter.tryParse('0xab');
      expect(f!.pattern, 'AB');
      expect(f.bitOffset, EpcFilter.defaultBitOffset);
    });

    test('accepts 0x prefix in the offset:hex form', () {
      final f = EpcFilter.tryParse('48:0x0614141');
      expect(f!.bitOffset, 48);
      expect(f.pattern, '0614141');
    });

    test('0x30 and 30 parse identically', () {
      expect(EpcFilter.tryParse('0x30'), EpcFilter.tryParse('30'));
    });

    test('accepts an uppercase 0X prefix', () {
      final f = EpcFilter.tryParse('0X30');
      expect(f!.pattern, '30');
    });

    test('rejects non-hex and negative offsets', () {
      expect(EpcFilter.tryParse('zz'), isNull);
      expect(EpcFilter.tryParse('-4:30'), isNull);
      expect(EpcFilter.tryParse('32:'), isNull);
      expect(EpcFilter.tryParse('32:xy'), isNull);
    });

    test('toChannelMap uses camelCase keys', () {
      final f = EpcFilter.tryParse('16:30')!;
      expect(f.toChannelMap(), {'bitOffset': 16, 'pattern': '30'});
    });

    test('equality by offset + pattern', () {
      expect(EpcFilter.tryParse('30'), EpcFilter.tryParse('32:30'));
      expect(EpcFilter.tryParse('30'), isNot(EpcFilter.tryParse('16:30')));
    });
  });
}
