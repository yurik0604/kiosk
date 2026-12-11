import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_status_provider.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/erp/data/erp_providers.dart';
import 'package:kiosk/src/features/erp/domain/sale_settings.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';

/// A terminal whose answer to each health check the test scripts.
class _ScriptedTerminal implements PaymentTerminal {
  _ScriptedTerminal(this.answers);

  final List<TerminalHealth> answers;
  int checks = 0;

  @override
  Future<TerminalHealth> checkHealth() async =>
      answers[checks++ % answers.length];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProviderContainer _container(
  PaymentTerminalSelection selection, {
  SaleSettings saleSettings = SaleSettings.none,
}) {
  final container = ProviderContainer(
    overrides: [
      saleSettingsProvider.overrideWithValue(saleSettings),
      paymentTerminalSelectionProvider.overrideWithValue(selection),
      paymentTerminalCheckIntervalProvider.overrideWithValue(
        const Duration(milliseconds: 5),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Collects the statuses the provider reports until [count] have arrived.
Future<List<PaymentTerminalStatus>> _statuses(
  ProviderContainer container,
  int count,
) async {
  final seen = <PaymentTerminalStatus>[];
  final done = Completer<void>();
  final sub = container.listen(paymentTerminalStatusProvider, (_, next) {
    final value = next.value;
    if (value == null || done.isCompleted) return;
    seen.add(value);
    if (seen.length == count) done.complete();
  }, fireImmediately: true);
  await done.future.timeout(const Duration(seconds: 2));
  sub.close();
  return seen;
}

void main() {
  test(
    'a set-up terminal is checked, then re-checked on an interval',
    () async {
      final terminal = _ScriptedTerminal([
        TerminalHealth.online,
        TerminalHealth.offline,
        TerminalHealth.online,
      ]);
      final container = _container(
        PaymentTerminalSelection.ready('synqpay', terminal),
      );

      expect(await _statuses(container, 4), [
        PaymentTerminalStatus.checking,
        PaymentTerminalStatus.online,
        PaymentTerminalStatus.offline,
        PaymentTerminalStatus.online,
      ]);
    },
  );

  test('stops checking once nothing watches the status', () async {
    final terminal = _ScriptedTerminal([TerminalHealth.online]);
    final container = _container(
      PaymentTerminalSelection.ready('synqpay', terminal),
    );

    await _statuses(container, 2);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final checksAfterClose = terminal.checks;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(terminal.checks, checksAfterClose);
  });

  test('a terminal that is not set up reports why, without checking', () async {
    final cases = {
      const KioskPaymentConfig(enabled: false): PaymentTerminalStatus.off,
      const KioskPaymentConfig(vendor: 'synqpay', missing: ['api_key']):
          PaymentTerminalStatus.notSetUp,
      const KioskPaymentConfig(vendor: 'nope'):
          PaymentTerminalStatus.unsupported,
    };
    for (final MapEntry(key: config, value: expected) in cases.entries) {
      final container = _container(PaymentTerminalSelection.select(config));
      expect(await _statuses(container, 1), [expected], reason: '$config');
    }

    final pending = _container(PaymentTerminalSelection.select(null));
    expect(await _statuses(pending, 1), [PaymentTerminalStatus.loading]);
  });

  group('canTakePaymentProvider', () {
    /// Whether a shopper may start, once the terminal status reached [after].
    Future<bool> canTakePayment(
      PaymentTerminalSelection selection, {
      SaleSettings saleSettings = SaleSettings.none,
      int after = 1,
    }) async {
      final container = _container(selection, saleSettings: saleSettings);
      final sub = container.listen(canTakePaymentProvider, (_, _) {});
      await _statuses(container, after);
      final result = container.read(canTakePaymentProvider);
      sub.close();
      return result;
    }

    test('a paired terminal that answers takes payment', () async {
      final terminal = _ScriptedTerminal([TerminalHealth.online]);
      expect(
        await canTakePayment(
          PaymentTerminalSelection.ready('synqpay', terminal),
          after: 2,
        ),
        isTrue,
      );
    });

    test('a terminal still being checked does not block', () async {
      final terminal = _ScriptedTerminal([TerminalHealth.online]);
      expect(
        await canTakePayment(
          PaymentTerminalSelection.ready('synqpay', terminal),
        ),
        isTrue,
      );
    });

    test('a terminal that stopped answering blocks', () async {
      final terminal = _ScriptedTerminal([TerminalHealth.offline]);
      expect(
        await canTakePayment(
          PaymentTerminalSelection.ready('synqpay', terminal),
          after: 2,
        ),
        isFalse,
      );
    });

    test('no usable terminal blocks (off, not paired, unsupported)', () async {
      for (final config in const [
        KioskPaymentConfig(enabled: false),
        KioskPaymentConfig(vendor: 'synqpay', missing: ['api_key']),
        KioskPaymentConfig(vendor: 'nope'),
      ]) {
        expect(
          await canTakePayment(PaymentTerminalSelection.select(config)),
          isFalse,
          reason: '$config',
        );
      }
    });

    test("an ERP that doesn't take cards blocks", () async {
      final terminal = _ScriptedTerminal([TerminalHealth.online]);
      expect(
        await canTakePayment(
          PaymentTerminalSelection.ready('synqpay', terminal),
          saleSettings: const SaleSettings(tenders: {}),
          after: 2,
        ),
        isFalse,
      );
    });
  });
}
