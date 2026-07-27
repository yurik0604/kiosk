import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_printer_config.dart';
import 'package:kiosk/src/features/printer/domain/printer_vendor.dart';

void main() {
  group('KioskPrinterConfig.fromJson', () {
    test('parses a printer_config object', () {
      final cfg = KioskPrinterConfig.fromJson(const {
        'vendor': 'SNBC BTP-S80',
        'ip': '192.168.1.80',
        'port': 9100,
        'enabled': true,
      });

      expect(cfg.vendor, 'SNBC BTP-S80');
      expect(cfg.ip, '192.168.1.80');
      expect(cfg.port, 9100);
      expect(cfg.enabled, isTrue);
      expect(cfg.isConfigured, isTrue);
    });

    test('defaults gracefully on an empty object', () {
      final cfg = KioskPrinterConfig.fromJson(const {});
      expect(cfg.vendor, '');
      expect(cfg.ip, '');
      expect(cfg.port, KioskPrinterConfig.defaultPort);
      expect(cfg.enabled, isTrue);
      expect(cfg.isConfigured, isFalse); // no ip → not usable
    });

    test('port defaults to 9100 when absent', () {
      final cfg = KioskPrinterConfig.fromJson(const {'ip': '10.0.0.5'});
      expect(cfg.port, 9100);
    });

    test('disabled printer is not configured even with an ip', () {
      final cfg = KioskPrinterConfig.fromJson(const {
        'ip': '10.0.0.5',
        'enabled': false,
      });
      expect(cfg.isConfigured, isFalse);
    });
  });

  group('KioskPrinterConfig.toPrinterConfig', () {
    test('maps vendor label, host and port through', () {
      final printer = KioskPrinterConfig.fromJson(const {
        'vendor': 'SNBC BTP-S80',
        'ip': '192.168.1.80',
        'port': 9100,
      }).toPrinterConfig();

      expect(printer.vendor, PrinterVendor.snbcBtpS80);
      expect(printer.host, '192.168.1.80');
      expect(printer.port, 9100);
    });

    test('unknown/blank vendor falls back to generic ESC/POS', () {
      const cfg = KioskPrinterConfig(ip: '10.0.0.5');
      expect(cfg.toPrinterConfig().vendor, PrinterVendor.escPosGeneric);
    });
  });
}
