import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_config.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_vendor.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';
import 'package:kiosk/src/features/rfid/domain/deactivation_config.dart';
import 'package:kiosk/src/features/rfid/domain/reader_vendor.dart';

void main() {
  group('DetacherConfig', () {
    test('defaults to disabled', () {
      expect(DetacherConfig.disabled.enabled, isFalse);
      expect(DetacherConfig.disabled.vendor, '');
    });

    test('parses and round-trips the backend block', () {
      final json = {'enabled': true, 'vendor': ' Sensormatic IDKM-1000 '};
      final config = DetacherConfig.fromJson(json);
      expect(config.enabled, isTrue);
      expect(config.vendor, 'Sensormatic IDKM-1000');
      expect(DetacherConfig.fromJson(config.toJson()), config);
    });

    test('the sold mark round-trips and defaults to the first word', () {
      expect(
        DetacherConfig.fromJson(const {'sold_mark': 'filterBit'}).soldMark,
        DetacherSoldMark.filterBit,
      );
      expect(
        DetacherConfig.fromJson(const {'sold_mark': 'bogus'}).soldMark,
        DetacherSoldMark.firstWord,
      );
      expect(DetacherConfig.disabled.soldMark, DetacherSoldMark.firstWord);
      const config = DetacherConfig(soldMark: DetacherSoldMark.filterBit);
      expect(config.toJson()['sold_mark'], 'filterBit');
      expect(DetacherConfig.fromJson(config.toJson()), config);
    });

    test('missing keys fall back to disabled', () {
      expect(DetacherConfig.fromJson(const {}), DetacherConfig.disabled);
    });
  });

  group('KioskRfidConfig detacher', () {
    test('absent on older backends → disabled', () {
      final rfid = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
      });
      expect(rfid.detacher, DetacherConfig.disabled);
    });

    test('is parsed, serialized and part of equality', () {
      final rfid = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'detacher': {'enabled': true, 'vendor': 'Sensormatic IDKM-1000'},
      });
      expect(
        rfid.detacher,
        const DetacherConfig(enabled: true, vendor: 'Sensormatic IDKM-1000'),
      );
      final again = KioskRfidConfig.fromJson(rfid.toJson());
      expect(again, rfid);
      expect(again.hashCode, rfid.hashCode);
      expect(
        KioskRfidConfig.fromJson(const {'vendor': 'Sensormatic IDX-4000'}),
        isNot(rfid),
      );
    });
  });

  group('DetacherVendor', () {
    test('resolves the backend label, trimmed and case-insensitive', () {
      expect(
        DetacherVendor.fromDisplayName(' sensormatic idkm-1000 '),
        DetacherVendor.sensormaticIdkm1000,
      );
      expect(DetacherVendor.fromDisplayName('Bogus'), isNull);
      expect(DetacherVendor.fromDisplayName(''), isNull);
      expect(DetacherVendor.fromDisplayName(null), isNull);
    });

    test('the IDKM-1000 pairs only with the IDX-4000', () {
      expect(DetacherVendor.sensormaticIdkm1000.pairedReaders, {
        ReaderVendor.sensormaticIdx4000,
      });
    });
  });

  group('DeactivationConfig.maskedEpc', () {
    const mask = DeactivationConfig(
      method: DeactivationMethod.maskEpc,
      maskWord: '1111',
    );

    test('word 2 replaces the first EPC word', () {
      expect(
        mask.maskedEpc('30361F8E9827A2C0001ECACC'),
        '11111F8E9827A2C0001ECACC',
      );
    });

    test('a later word replaces the matching EPC word', () {
      const word3 = DeactivationConfig(
        method: DeactivationMethod.maskEpc,
        maskWord: 'abcd',
        wordPointer: 3,
      );
      expect(
        word3.maskedEpc('30361f8e9827a2c0001ecacc'),
        '3036ABCD9827A2C0001ECACC',
      );
    });

    test('leaves the EPC alone when nothing is written', () {
      const epc = '30361F8E9827A2C0001ECACC';
      expect(DeactivationConfig.disabled.maskedEpc(epc), epc);
      const outside = DeactivationConfig(
        method: DeactivationMethod.maskEpc,
        maskWord: '1111',
        wordPointer: 40,
      );
      expect(outside.maskedEpc(epc), epc);
      const header = DeactivationConfig(
        method: DeactivationMethod.maskEpc,
        maskWord: '1111',
        wordPointer: 1, // the PC word, not part of the EPC
      );
      expect(header.maskedEpc(epc), epc);
    });
  });
}
