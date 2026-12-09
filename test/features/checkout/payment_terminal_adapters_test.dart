import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/simulated_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_client.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_settings.dart';
import 'package:kiosk/src/features/checkout/data/unavailable_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';

import 'payment_terminal_conformance.dart';
import 'synqpay/fake_synqpay_device.dart';

/// Every adapter in the registry, plus the fallbacks, runs the contract.
void main() {
  runPaymentTerminalConformance(
    'simulator',
    () => SimulatedPaymentTerminal(
      cardDelay: Duration.zero,
      authDelay: Duration.zero,
    ),
  );

  runPaymentTerminalConformance(
    'simulator without lookup / void',
    () => SimulatedPaymentTerminal(
      capabilities: TerminalCapabilities.none,
      cardDelay: Duration.zero,
      authDelay: Duration.zero,
    ),
  );

  runPaymentTerminalConformance(
    'synqpay',
    () => SynqpayPaymentTerminal(
      settings: const SynqpaySettings(host: '10.0.0.9', apiKey: '1234abcd'),
      client: SynqpayClient(FakeSynqpayDevice()),
      pollInterval: const Duration(milliseconds: 5),
      idleWait: const Duration(milliseconds: 200),
    ),
  );

  runPaymentTerminalConformance(
    'unavailable terminal',
    () => const UnavailablePaymentTerminal('test'),
    approves: false,
  );

  test('every registered vendor has a conformance run above', () {
    // Registering a vendor without adding its run here fails this test.
    expect(paymentTerminalAdapters.keys, {
      KioskPaymentConfig.simulatorVendor,
      synqpayVendor,
    });
  });
}
