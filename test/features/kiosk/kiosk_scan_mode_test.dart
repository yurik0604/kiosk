import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_scan_mode.dart';

void main() {
  group('Kiosk.scanMode', () {
    test('reads the scan mode the dashboard set and caches it', () {
      final kiosk = Kiosk.fromJson({'id': 3, 'scan_mode': 'barcode'});
      expect(kiosk.scanMode, KioskScanMode.barcode);
      expect(kiosk.scanMode.usesRfidReader, isFalse);
      expect(kiosk.toJson()['scan_mode'], 'barcode');
      expect(Kiosk.fromJson(kiosk.toJson()), kiosk);
    });

    test('no or an unknown scan mode keeps the RFID reader', () {
      for (final raw in [null, '', 'camera', 42, ' rfid ']) {
        final kiosk = Kiosk.fromJson({'id': 3, 'scan_mode': raw});
        expect(kiosk.scanMode, KioskScanMode.rfid, reason: '$raw');
        expect(kiosk.scanMode.usesRfidReader, isTrue);
      }
    });

    test('a kiosk whose scan mode changes is a different kiosk config', () {
      final rfid = Kiosk.fromJson({'id': 3});
      final barcode = rfid.copyWith(scanMode: KioskScanMode.barcode);
      expect(barcode, isNot(rfid));
      expect(barcode.hashCode, isNot(rfid.hashCode));
    });
  });
}
