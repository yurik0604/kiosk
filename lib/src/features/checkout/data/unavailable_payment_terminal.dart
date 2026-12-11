import '../domain/payment_plan.dart';
import '../domain/payment_terminal.dart';
import '../domain/payment_transaction.dart';

/// The terminal used when card payment can't be offered: payment turned off,
/// a vendor this app has no adapter for, or the kiosk not loaded yet.
///
/// It never charges, so every charge ends at once with a definitive `error`
/// (no money can have moved). It has no recovery capabilities, which sends any
/// interrupted payment to staff rather than guessing.
class UnavailablePaymentTerminal implements PaymentTerminal {
  const UnavailablePaymentTerminal(this.reason);

  /// Why card payment is unavailable (logged and shown to staff).
  final String reason;

  @override
  TerminalCapabilities get capabilities => TerminalCapabilities.none;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() => cancel();

  @override
  Future<TerminalHealth> checkHealth() async => TerminalHealth.offline;

  @override
  Stream<PaymentTransaction> charge(
    double amount, {
    required String reference,
    PaymentPlan plan = PaymentPlan.single,
  }) => Stream.value(
    PaymentTransaction(
      status: PaymentTransactionStatus.error,
      amount: amount,
      message: 'card payment unavailable: $reason',
    ),
  );

  @override
  Future<void> cancel() async {}

  @override
  Future<TerminalLookupResult> lookup(String reference) =>
      throw UnsupportedError('lookup');

  @override
  Future<bool> voidCharge(String reference) => throw UnsupportedError('void');
}
