import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../erp/data/erp_providers.dart';
import '../domain/payment_method.dart';
import '../domain/payment_terminal.dart';
import 'payment_terminal_registry.dart';

/// Whether the checkout offers the card tile: a usable terminal, and a tender
/// the store's ERP can record (OTECH: card only), so a shopper can't pay with
/// something that would be rejected after charging.
final cardPaymentOfferedProvider = Provider<bool>(
  (ref) =>
      ref.watch(cardPaymentAvailableProvider) &&
      ref
          .watch(saleSettingsProvider)
          .supportsTender(PaymentMethod.creditCard.txnMethod),
);

/// Whether a shopper can pay here right now, checked before a session starts:
/// the card is offered (the only tender that takes money today — gift cards
/// only say they're coming soon) and the terminal answered its last check.
/// A check still under way doesn't block: only a failed one does.
final canTakePaymentProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(cardPaymentOfferedProvider) &&
      ref.watch(paymentTerminalStatusProvider).value !=
          PaymentTerminalStatus.offline,
);

/// The payment terminal's state for the staff status indicator: the kiosk's
/// payment setup and, when it is set up, whether the terminal answers.
enum PaymentTerminalStatus {
  /// The kiosk's payment config hasn't loaded yet.
  loading,

  /// Card payment is turned off for this kiosk.
  off,

  /// Settings are missing — e.g. the terminal isn't paired with this kiosk.
  notSetUp,

  /// The configured terminal vendor isn't supported by this build.
  unsupported,

  /// Set up; the first check of the terminal is under way.
  checking,

  /// Set up, and the terminal answered the last check.
  online,

  /// Set up, but the terminal didn't answer the last check.
  offline;

  /// The status for a terminal that is set up, after a check.
  static PaymentTerminalStatus fromHealth(TerminalHealth health) =>
      switch (health) {
        TerminalHealth.online => online,
        TerminalHealth.offline => offline,
      };
}

/// How often [paymentTerminalStatusProvider] re-checks the terminal.
final paymentTerminalCheckIntervalProvider = Provider<Duration>(
  (_) => const Duration(seconds: 30),
);

/// The payment terminal's status, re-checked every
/// [paymentTerminalCheckIntervalProvider] while something watches it (the
/// home screen's status icons) and not at all otherwise. Restarts when the
/// kiosk's terminal selection changes (new settings, a new pairing).
final paymentTerminalStatusProvider =
    StreamProvider.autoDispose<PaymentTerminalStatus>((ref) async* {
      final selection = ref.watch(paymentTerminalSelectionProvider);
      switch (selection.status) {
        case PaymentTerminalSelectionStatus.pending:
          yield PaymentTerminalStatus.loading;
          return;
        case PaymentTerminalSelectionStatus.disabled:
          yield PaymentTerminalStatus.off;
          return;
        case PaymentTerminalSelectionStatus.incomplete:
          yield PaymentTerminalStatus.notSetUp;
          return;
        case PaymentTerminalSelectionStatus.unsupported:
          yield PaymentTerminalStatus.unsupported;
          return;
        case PaymentTerminalSelectionStatus.ready:
          break;
      }

      final interval = ref.watch(paymentTerminalCheckIntervalProvider);
      var disposed = false;
      ref.onDispose(() => disposed = true);

      yield PaymentTerminalStatus.checking;
      while (!disposed) {
        final health = await selection.terminal.checkHealth();
        if (disposed) return;
        yield PaymentTerminalStatus.fromHealth(health);
        await Future<void>.delayed(interval);
      }
    });
