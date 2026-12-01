import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/data/detacher_registry.dart';
import 'package:kiosk/src/features/detacher/data/sensormatic_pos_detacher.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_config.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_vendor.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';

KioskRfidConfig _rfid({
  String reader = 'Sensormatic IDX-4000',
  String ip = '192.168.68.60',
  bool enabled = true,
  String detacher = 'Sensormatic IDKM-1000',
  String soldMark = 'firstWord',
}) => KioskRfidConfig.fromJson({
  'vendor': reader,
  'ip': ip,
  'detacher': {'enabled': enabled, 'vendor': detacher, 'sold_mark': soldMark},
});

void main() {
  group('DetacherSelection.select', () {
    test('no kiosk yet → pending', () {
      final s = DetacherSelection.select(null, posId: 'k');
      expect(s.status, DetacherSelectionStatus.pending);
      expect(s.isAvailable, isFalse);
      expect(s.detacher, isNull);
    });

    test('switched off → disabled', () {
      final s = DetacherSelection.select(_rfid(enabled: false), posId: 'k');
      expect(s.status, DetacherSelectionStatus.disabled);
      expect(s.detacher, isNull);
    });

    test('the IDKM-1000 with the IDX-4000 → the Sensormatic adapter', () {
      final s = DetacherSelection.select(_rfid(), posId: 'kiosk5');
      expect(s.status, DetacherSelectionStatus.ready);
      expect(s.isAvailable, isTrue);
      expect(s.detacher, isA<SensormaticPosDetacher>());
      expect(s.detacher!.needsReaderHandover, isTrue);
      s.detacher!.dispose();
    });

    test('the configured sold mark reaches the Sensormatic adapter', () {
      final s = DetacherSelection.select(
        _rfid(soldMark: 'filterBit'),
        posId: 'kiosk5',
      );
      final adapter = s.detacher! as SensormaticPosDetacher;
      expect(adapter.soldMark, DetacherSoldMark.filterBit);
      adapter.dispose();
    });

    test('an unknown detacher is refused, not guessed', () {
      final s = DetacherSelection.select(
        _rfid(detacher: 'Other Detacher'),
        posId: 'k',
      );
      expect(s.status, DetacherSelectionStatus.unsupported);
      expect(s.detacher, isNull);
    });

    test('a known detacher without an adapter in this build is refused', () {
      final s = DetacherSelection.select(
        _rfid(),
        posId: 'k',
        adapters: const {},
      );
      expect(s.status, DetacherSelectionStatus.unsupported);
    });

    test('a detacher the reader cannot drive → unpaired', () {
      for (final reader in ['Keonn AdvanReader-160', '']) {
        final s = DetacherSelection.select(_rfid(reader: reader), posId: 'k');
        expect(s.status, DetacherSelectionStatus.unpaired, reason: reader);
        expect(s.detacher, isNull);
      }
    });

    test('a reader without an address → unsupported', () {
      final s = DetacherSelection.select(_rfid(ip: ''), posId: 'k');
      expect(s.status, DetacherSelectionStatus.unsupported);
    });

    test('every adapter is for a vendor that names its paired readers', () {
      for (final vendor in detacherAdapters.keys) {
        expect(vendor.pairedReaders, isNotEmpty, reason: vendor.id);
      }
      expect(detacherAdapters.keys, {DetacherVendor.sensormaticIdkm1000});
    });
  });
}
