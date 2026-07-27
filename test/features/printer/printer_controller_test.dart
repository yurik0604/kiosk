import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kiosk/src/features/printer/data/printer_controller.dart';
import 'package:kiosk/src/features/printer/domain/printer_config.dart';
import 'package:kiosk/src/features/printer/domain/printer_vendor.dart';
import 'package:kiosk/src/features/printer/domain/sample_receipt.dart';

void main() {
  ProviderContainer makeContainer() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('starts unconfigured', () {
    final c = makeContainer();
    final state = c.read(printerControllerProvider);
    expect(state.status, PrinterStatus.unconfigured);
    expect(state.isConfigured, isFalse);
  });

  test('applyConfig with a host → ready and configured', () {
    final c = makeContainer();
    c.read(printerControllerProvider.notifier).applyConfig(
          const PrinterConfig(
            vendor: PrinterVendor.snbcBtpS80,
            host: '192.168.1.80',
          ),
        );
    final state = c.read(printerControllerProvider);
    expect(state.status, PrinterStatus.ready);
    expect(state.isConfigured, isTrue);
    expect(state.config?.host, '192.168.1.80');
  });

  test('applyConfig with an empty host → unconfigured (simulated path)', () {
    final c = makeContainer();
    c.read(printerControllerProvider.notifier).applyConfig(
          const PrinterConfig(vendor: PrinterVendor.escPosGeneric, host: ''),
        );
    final state = c.read(printerControllerProvider);
    expect(state.status, PrinterStatus.unconfigured);
    expect(state.isConfigured, isFalse);
  });

  test('initFromServer applies the server config (runtime source of truth)',
      () async {
    final c = makeContainer();
    await c.read(printerControllerProvider.notifier).initFromServer(
          const PrinterConfig(
            vendor: PrinterVendor.snbcBtpS80,
            host: '10.0.0.9',
            port: 9100,
          ),
        );
    final state = c.read(printerControllerProvider);
    expect(state.status, PrinterStatus.ready);
    expect(state.config?.host, '10.0.0.9');
  });

  test('print throws when unconfigured (no printer to send to)', () async {
    final c = makeContainer();
    final doc = buildSampleReceipt(
      timestamp: DateTime.fromMillisecondsSinceEpoch(0),
    );
    await expectLater(
      c.read(printerControllerProvider.notifier).print(doc),
      throwsA(anything),
    );
    // Status is unchanged (never entered "printing") since it rejected up front.
    expect(c.read(printerControllerProvider).status,
        PrinterStatus.unconfigured);
  });

  test('refreshStatus on an unconfigured printer yields no-reply / unknown',
      () async {
    final c = makeContainer();
    final hw = await c.read(printerControllerProvider.notifier).refreshStatus();
    expect(hw.answered, isFalse);
    expect(c.read(printerControllerProvider).hardware, isNotNull);
    expect(c.read(printerControllerProvider).hardware!.answered, isFalse);
  });

  test('applyConfig clears a stale hardware snapshot', () async {
    final c = makeContainer();
    // Seed a hardware snapshot (unknown), then change config → it should clear.
    await c.read(printerControllerProvider.notifier).refreshStatus();
    expect(c.read(printerControllerProvider).hardware, isNotNull);
    c.read(printerControllerProvider.notifier).applyConfig(
          const PrinterConfig(
            vendor: PrinterVendor.snbcBtpS80,
            host: '192.168.1.80',
          ),
        );
    expect(c.read(printerControllerProvider).hardware, isNull);
  });
}
