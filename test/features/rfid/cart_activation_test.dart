import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';
import 'package:kiosk/src/features/rfid/data/channel_rfid_reader.dart';
import 'package:kiosk/src/features/rfid/domain/cart_activation.dart';

import 'package:flutter/services.dart';

void main() {
  group('CartActivation', () {
    test('disabled activation is not active', () {
      expect(CartActivation.disabled.isActive, isFalse);
      expect(const CartActivation(cycleActivation: false).isActive, isFalse);
    });

    test('enabled with positive windows is active', () {
      const a =
          CartActivation(cycleActivation: true, readMs: 800, idleMs: 2000);
      expect(a.isActive, isTrue);
    });

    test('enabled but non-positive window is not active', () {
      expect(
          const CartActivation(cycleActivation: true, readMs: 0, idleMs: 500)
              .isActive,
          isFalse);
      expect(
          const CartActivation(cycleActivation: true, readMs: 500, idleMs: 0)
              .isActive,
          isFalse);
    });

    test('mode round-trips through id', () {
      expect(DutyCycleMode.fromId('native'), DutyCycleMode.native);
      expect(DutyCycleMode.fromId('host'), DutyCycleMode.host);
      expect(DutyCycleMode.fromId(null), DutyCycleMode.host); // default
      expect(DutyCycleMode.fromId('bogus'), DutyCycleMode.host);
    });

    test('rereadOnCycle defaults to true', () {
      expect(const CartActivation(cycleActivation: true).rereadOnCycle, isTrue);
    });

    test('json round-trip', () {
      const a = CartActivation(
        cycleActivation: true,
        readMs: 600,
        idleMs: 1500,
        mode: DutyCycleMode.native,
        rereadOnCycle: false,
      );
      final back = CartActivation.fromJson(a.toJson());
      expect(back, a);
    });

    test('json uses cycle_activation key', () {
      const a = CartActivation(cycleActivation: true);
      expect(a.toJson()['cycle_activation'], isTrue);
      expect(a.toJson().containsKey('enabled'), isFalse);
    });

    test('fromJson reads cycle_activation', () {
      final back = CartActivation.fromJson(const {
        'cycle_activation': true,
        'read_ms': 600,
        'idle_ms': 1500,
        'mode': 'host',
      });
      expect(back.cycleActivation, isTrue);
    });

    test('fromJson still accepts legacy enabled key', () {
      final back = CartActivation.fromJson(const {
        'enabled': true,
        'read_ms': 600,
        'idle_ms': 1500,
        'mode': 'host',
      });
      expect(back.cycleActivation, isTrue);
    });

    test('json omitting reread_on_cycle defaults to true', () {
      final back = CartActivation.fromJson(const {
        'cycle_activation': true,
        'read_ms': 600,
        'idle_ms': 1500,
        'mode': 'host',
      });
      expect(back.rereadOnCycle, isTrue);
    });

    test('channel map carries the wire fields', () {
      const a = CartActivation(
        cycleActivation: true,
        readMs: 700,
        idleMs: 1200,
        mode: DutyCycleMode.native,
        rereadOnCycle: false,
      );
      expect(a.toChannelMap(), {
        'cycleActivation': true,
        'readMs': 700,
        'idleMs': 1200,
        'mode': 'native',
        'rereadOnCycle': false,
      });
    });
  });

  group('KioskRfidConfig cart_activation', () {
    test('parses nested cart_activation and maps into ReaderConfig', () {
      final cfg = KioskRfidConfig.fromJson({
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.1.50',
        'port': 5084,
        'cart_activation': {
          'cycle_activation': true,
          'read_ms': 900,
          'idle_ms': 1800,
          'mode': 'host',
        },
      });
      expect(cfg.cartActivation.cycleActivation, isTrue);
      expect(cfg.cartActivation.readMs, 900);
      expect(cfg.cartActivation.idleMs, 1800);
      expect(cfg.cartActivation.mode, DutyCycleMode.host);

      final reader = cfg.toReaderConfig();
      expect(reader.cartActivation, cfg.cartActivation);
    });

    test('missing cart_activation defaults to disabled', () {
      final cfg = KioskRfidConfig.fromJson({
        'vendor': 'Sensormatic IDX-4000',
        'ip': '192.168.1.50',
      });
      expect(cfg.cartActivation.cycleActivation, isFalse);
      expect(cfg.toReaderConfig().cartActivation.isActive, isFalse);
    });
  });

  group('ChannelRfidReader.startInventory args', () {
    const channel = MethodChannel('kiosk/rfid');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('active activation sends duty-cycle args', () async {
      final reader = ChannelRfidReader();
      await reader.startInventory(const CartActivation(
        cycleActivation: true,
        readMs: 800,
        idleMs: 2000,
        mode: DutyCycleMode.host,
      ));
      final start = calls.firstWhere((c) => c.method == 'startInventory');
      expect(start.arguments, {
        'cycleActivation': true,
        'readMs': 800,
        'idleMs': 2000,
        'mode': 'host',
        'rereadOnCycle': true,
      });
    });

    test('disabled/absent activation sends null (continuous read)', () async {
      final reader = ChannelRfidReader();
      await reader.startInventory(); // none
      await reader.startInventory(CartActivation.disabled);
      final starts = calls.where((c) => c.method == 'startInventory').toList();
      expect(starts, hasLength(2));
      expect(starts[0].arguments, isNull);
      expect(starts[1].arguments, isNull);
    });
  });
}
