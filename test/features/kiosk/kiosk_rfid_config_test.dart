import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';
import 'package:kiosk/src/features/rfid/domain/reader_vendor.dart';
import 'package:kiosk/src/features/rfid/domain/singulation_settings.dart';

void main() {
  group('KioskRfidConfig.fromJson — map shape', () {
    test('parses per-antenna map with power + rssi_threshold', () {
      final cfg = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.1.50',
        'port': 5084,
        'prevent_duplicates': true,
        'antennas': {
          '1': {'enabled': true, 'power': 5, 'rssi_threshold': -60},
          '2': {'enabled': true, 'power': 18},
          '3': {'enabled': false},
        },
        'mask': '',
      });

      expect(cfg.vendor, 'Sensormatic IDX-4000');
      expect(cfg.ip, '192.168.1.50');
      expect(cfg.port, 5084);
      expect(cfg.preventDuplicates, isTrue);
      expect(cfg.antennas.keys.toSet(), {1, 2, 3});
      expect(cfg.antennas[1]!.enabled, isTrue);
      expect(cfg.antennas[1]!.power, 5.0);
      expect(cfg.antennas[1]!.rssiThreshold, -60);
      expect(cfg.antennas[2]!.power, 18.0);
      expect(cfg.antennas[2]!.rssiThreshold, isNull);
      expect(cfg.antennas[3]!.enabled, isFalse);
      expect(cfg.antennas[3]!.power, isNull);
    });

    test('round-trips through toJson (map shape)', () {
      const source = {
        'vendor': 'Sensormatic IDX-4000',
        'ip': '10.0.0.5',
        'port': 5084,
        'prevent_duplicates': false,
        'antennas': {
          '1': {'enabled': true, 'power': 12.0, 'rssi_threshold': -55},
          '2': {'enabled': false},
        },
        'mask': '',
        'cart_activation': null,
      };
      final cfg = KioskRfidConfig.fromJson(source);
      final json = cfg.toJson();
      final reparsed = KioskRfidConfig.fromJson(json);
      expect(reparsed, cfg);
    });

    test('defaults gracefully on an empty/unconfigured object', () {
      final cfg = KioskRfidConfig.fromJson(const {});
      expect(cfg.vendor, '');
      expect(cfg.ip, '');
      expect(cfg.port, isNull);
      expect(cfg.preventDuplicates, isFalse);
      expect(cfg.antennas, isEmpty);
      expect(cfg.isConfigured, isFalse);
    });
  });

  group('KioskRfidConfig.fromJson — legacy list shape (backward compat)', () {
    test('parses legacy [antennas] + index-aligned [power] lists', () {
      final cfg = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.1.50',
        'antennas': [1, 2, 3, 4],
        'power': [18, 20, 15, 10],
      });

      expect(cfg.antennas.keys.toSet(), {1, 2, 3, 4});
      expect(cfg.antennas[1]!.enabled, isTrue);
      expect(cfg.antennas[1]!.power, 18.0);
      expect(cfg.antennas[2]!.power, 20.0);
      expect(cfg.antennas[3]!.power, 15.0);
      expect(cfg.antennas[4]!.power, 10.0);
    });

    test('legacy antennas without a power list → no power set', () {
      final cfg = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'antennas': [1, 2],
      });
      expect(cfg.antennas.keys.toSet(), {1, 2});
      expect(cfg.antennas[1]!.power, isNull);
      expect(cfg.antennas[1]!.enabled, isTrue);
    });
  });

  group('KioskRfidConfig.toReaderConfig', () {
    test('maps vendor label, host, port and prevent-duplicates through', () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.1.50',
        'port': 5084,
        'prevent_duplicates': true,
        'antennas': {
          '1': {'enabled': true, 'power': 18},
        },
      }).toReaderConfig();

      expect(reader.vendor, ReaderVendor.sensormaticIdx4000);
      expect(reader.host, '192.168.1.50');
      expect(reader.port, 5084);
      expect(reader.preventDuplicates, isTrue);
    });

    test('antennas map passes through to ReaderConfig unchanged', () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'antennas': {
          '1': {'enabled': true, 'power': 5, 'rssi_threshold': -60},
          '4': {'enabled': false},
        },
      }).toReaderConfig();

      expect(reader.antennas.keys.toSet(), {1, 4});
      expect(reader.antennas[1]!.power, 5.0);
      expect(reader.antennas[1]!.rssiThreshold, -60);
      expect(reader.antennas[4]!.enabled, isFalse);
      expect(reader.enabledAntennas, [1]);
    });

    test('port defaults to 5084 when null', () {
      const cfg = KioskRfidConfig(vendor: 'Sensormatic IDX-4000', ip: 'x');
      expect(cfg.toReaderConfig().port, 5084);
    });

    test('unknown/blank vendor falls back to the first known vendor', () {
      const cfg = KioskRfidConfig(vendor: '', ip: 'x');
      expect(cfg.toReaderConfig().vendor, ReaderVendor.values.first);
    });
  });

  group('ReaderConfig.toChannelMap — antennas payload', () {
    test('serializes antennas as a string-keyed map for the channel', () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'antennas': {
          '1': {'enabled': true, 'power': 5, 'rssi_threshold': -60},
          '2': {'enabled': false},
        },
      }).toReaderConfig();

      final map = reader.toChannelMap();
      final antennas = map['antennas'] as Map;
      expect(antennas.keys.toSet(), {'1', '2'});
      final a1 = antennas['1'] as Map;
      expect(a1['enabled'], isTrue);
      expect(a1['power'], 5.0);
      expect(a1['rssiThreshold'], -60);
      final a2 = antennas['2'] as Map;
      expect(a2['enabled'], isFalse);
      expect(a2.containsKey('power'), isFalse);
    });

    test('mask parses into epcFilter and rides the channel payload', () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'mask': '30',
      }).toReaderConfig();

      expect(reader.epcFilter, isNotNull);
      expect(reader.epcFilter!.pattern, '30');
      final map = reader.toChannelMap();
      expect(map['epcFilter'], {'bitOffset': 32, 'pattern': '30'});
    });

    test('empty mask → null epcFilter (channel sends null)', () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'mask': '',
      }).toReaderConfig();

      expect(reader.epcFilter, isNull);
      expect(reader.toChannelMap()['epcFilter'], isNull);
    });
  });

  group('KioskRfidConfig — singulation (session/target)', () {
    test('parses the nested singulation object', () {
      final cfg = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'singulation': {'session': 2, 'target': 'single', 'tag_population': 30},
      });
      expect(cfg.singulation.session, 2);
      expect(cfg.singulation.target, SingulationTarget.single);
      expect(cfg.singulation.tagPopulation, 30);
    });

    test('defaults to the cart profile (S0 + dual) when absent', () {
      final cfg = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
      });
      expect(cfg.singulation, SingulationSettings.cartDefault);
      expect(cfg.singulation.session, 0);
      expect(cfg.singulation.target, SingulationTarget.dual);
    });

    test('round-trips through toJson', () {
      final cfg = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'singulation': {'session': 1, 'target': 'dual'},
      });
      expect(KioskRfidConfig.fromJson(cfg.toJson()), cfg);
    });

    test('maps through to ReaderConfig and onto the channel payload', () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
        'singulation': {'session': 3, 'target': 'single'},
      }).toReaderConfig();

      expect(reader.singulation.session, 3);
      expect(reader.singulation.target, SingulationTarget.single);
      expect(reader.toChannelMap()['singulation'], {
        'session': 3,
        'target': 'single',
      });
    });

    test('default config still emits a singulation channel payload (S0/dual)',
        () {
      final reader = KioskRfidConfig.fromJson(const {
        'vendor': 'Sensormatic IDX-4000',
        'ip': 'x',
      }).toReaderConfig();
      expect(reader.toChannelMap()['singulation'], {
        'session': 0,
        'target': 'dual',
      });
    });
  });
}
