import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/simulated_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/data/unavailable_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';

import 'payment_terminal_conformance.dart';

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
    'unavailable terminal',
    () => const UnavailablePaymentTerminal('test'),
    approves: false,
  );

  test('every registered vendor has a conformance run above', () {
    // Registering a vendor without adding its run here fails this test.
    expect(paymentTerminalAdapters.keys, {KioskPaymentConfig.simulatorVendor});
  });
}
