import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';
import 'package:kiosk/src/features/rfid/domain/deactivation_config.dart';

void main() {
  group('DeactivationConfig', () {
    test('defaults to disabled / inactive', () {
      const c = DeactivationConfig.disabled;
      expect(c.method, DeactivationMethod.none);
      expect(c.isActive, isFalse);
    });

    test('maskEpc with a valid 4-hex word is active', () {
      const c = DeactivationConfig(
        method: DeactivationMethod.maskEpc,
        maskWord: '1111',
      );
      expect(c.isActive, isTrue);
      expect(c.wordPointer, 2); // default SGTIN header word
    });

    test('maskEpc with an invalid word is inactive', () {
      for (final bad in ['', '11', '111', '11111', 'GG11', '0x11']) {
        final c = DeactivationConfig(
          method: DeactivationMethod.maskEpc,
          maskWord: bad,
        );
        expect(c.isActive, isFalse, reason: 'word "$bad" should be invalid');
      }
    });

    test('easBit and kill are declared but not yet active', () {
      const eas = DeactivationConfig(method: DeactivationMethod.easBit);
      const kill = DeactivationConfig(method: DeactivationMethod.kill);
      expect(eas.isActive, isFalse);
      expect(kill.isActive, isFalse);
    });

    test('method id round-trips', () {
      for (final m in DeactivationMethod.values) {
        expect(DeactivationMethod.fromId(m.id), m);
      }
      // Legacy/aliased ids.
      expect(DeactivationMethod.fromId('mask'), DeactivationMethod.maskEpc);
      expect(DeactivationMethod.fromId('eas'), DeactivationMethod.easBit);
      expect(DeactivationMethod.fromId(null), DeactivationMethod.none);
      expect(DeactivationMethod.fromId('bogus'), DeactivationMethod.none);
    });

    test('json round-trip', () {
      const c = DeactivationConfig(
        method: DeactivationMethod.maskEpc,
        maskWord: 'ABCD',
        wordPointer: 3,
      );
      final round = DeactivationConfig.fromJson(c.toJson());
      expect(round, c);
    });

    test('channel map carries the wire fields', () {
      const c = DeactivationConfig(
        method: DeactivationMethod.maskEpc,
        maskWord: '1111',
        wordPointer: 2,
      );
      expect(c.toChannelMap(), {
        'method': 'maskEpc',
        'maskWord': '1111',
        'wordPointer': 2,
      });
    });
  });

  group('KioskRfidConfig deactivation', () {
    test('parses nested deactivation and threads into ReaderConfig', () {
      final cfg = KioskRfidConfig.fromJson({
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.68.60',
        'deactivation': {
          'method': 'maskEpc',
          'mask_word': '1111',
          'word_pointer': 2,
        },
      });
      expect(cfg.deactivation.method, DeactivationMethod.maskEpc);
      expect(cfg.deactivation.maskWord, '1111');

      final reader = cfg.toReaderConfig();
      expect(reader.deactivation, cfg.deactivation);
      // And it survives the channel serialization.
      expect(reader.toChannelMap()['deactivation'], {
        'method': 'maskEpc',
        'maskWord': '1111',
        'wordPointer': 2,
      });
    });

    test('missing deactivation defaults to disabled', () {
      final cfg = KioskRfidConfig.fromJson({
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.68.60',
      });
      expect(cfg.deactivation, DeactivationConfig.disabled);
      expect(cfg.deactivation.isActive, isFalse);
    });
  });
}
