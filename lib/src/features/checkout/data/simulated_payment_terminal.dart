import 'dart:async';
import 'dart:math';

import '../domain/payment_plan.dart';
import '../domain/payment_terminal.dart';
import '../domain/payment_transaction.dart';
import 'demo_card_approval.dart';

/// Development stand-in for an EMV terminal SDK. Supports lookup and void (in
/// memory, so a restart forgets its charges — recovery then sees `notFound`).
///
/// [loseResultAfterCharge] simulates the dangerous case: the card IS charged
/// but the result never reaches the kiosk (connection dropped), so the kiosk
/// sees `outcomeUnknown` and must recover through [lookup].
class SimulatedPaymentTerminal implements PaymentTerminal {
  SimulatedPaymentTerminal({
    Random? random,
    this.capabilities = const TerminalCapabilities(
      canLookup: true,
      canVoid: true,
      canSplitPayments: true,
    ),
    this.loseResultAfterCharge = false,
    this.cardDelay = const Duration(seconds: 3),
    this.authDelay = const Duration(seconds: 2),
  }) : _random = random ?? Random();

  final Random _random;

  @override
  final TerminalCapabilities capabilities;

  bool loseResultAfterCharge;
  final Duration cardDelay;
  final Duration authDelay;

  /// Approved charges by merchant reference (the terminal's own journal).
  final Map<String, Map<String, dynamic>> _journal = {};

  StreamController<PaymentTransaction>? _controller;
  Timer? _scheduled;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() => cancel();

  @override
  Future<TerminalHealth> checkHealth() async => TerminalHealth.online;

  @override
  Stream<PaymentTransaction> charge(
    double amount, {
    required String reference,
    PaymentPlan plan = PaymentPlan.single,
  }) {
    _controller?.close();
    _scheduled?.cancel();

    final controller = StreamController<PaymentTransaction>();
    _controller = controller;

    final txnId =
        'SIM-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';

    void emit(PaymentTransaction txn) {
      if (!controller.isClosed) controller.add(txn);
    }

    emit(
      PaymentTransaction(
        status: PaymentTransactionStatus.waitingForCard,
        transactionId: txnId,
        amount: amount,
      ),
    );

    _scheduled = Timer(cardDelay, () {
      emit(
        PaymentTransaction(
          status: PaymentTransactionStatus.processing,
          transactionId: txnId,
          amount: amount,
        ),
      );

      _scheduled = Timer(authDelay, () {
        final approval = _simulatedApproval(txnId, reference, amount, plan);
        _journal[reference] = approval;
        if (loseResultAfterCharge) {
          // Charged, but the kiosk never hears about it.
          emit(
            PaymentTransaction(
              status: PaymentTransactionStatus.outcomeUnknown,
              transactionId: txnId,
              amount: amount,
              message: 'connection to terminal lost',
            ),
          );
        } else {
          // Stop at "approved": the receipt chain is driven by the controller.
          emit(
            PaymentTransaction(
              status: PaymentTransactionStatus.approved,
              transactionId: txnId,
              amount: amount,
              terminalResponse: approval,
            ),
          );
        }
        controller.close();
      });
    });

    return controller.stream;
  }

  @override
  Future<TerminalLookupResult> lookup(String reference) async {
    if (!capabilities.canLookup) throw UnsupportedError('lookup');
    final approval = _journal[reference];
    return approval == null
        ? const TerminalLookupResult(TerminalLookupStatus.notFound)
        : TerminalLookupResult(
            TerminalLookupStatus.approved,
            terminalResponse: approval,
          );
  }

  @override
  Future<bool> voidCharge(String reference) async {
    if (!capabilities.canVoid) throw UnsupportedError('void');
    return _journal.remove(reference) != null;
  }

  /// A demo approval shaped like a real terminal's (a random card, real
  /// BIN prefixes and Shva codes), so the receipt, the ERP tender mapping and
  /// the transaction log run end-to-end in development. Marked `simulated`.
  Map<String, dynamic> _simulatedApproval(
    String txnId,
    String reference,
    double amount,
    PaymentPlan plan,
  ) => demoCardApproval(
    amount: amount,
    transactionId: txnId,
    plan: plan,
    reference: reference,
    random: _random,
  );

  /// Cancels a charge that hasn't reached authorization. The simulator knows
  /// for certain nothing was charged, so this is a definitive `error`.
  @override
  Future<void> cancel() async {
    _scheduled?.cancel();
    _scheduled = null;
    final controller = _controller;
    if (controller != null && !controller.isClosed) {
      controller.add(
        const PaymentTransaction(
          status: PaymentTransactionStatus.error,
          message: 'cancelled',
          cancelled: true,
        ),
      );
      await controller.close();
    }
    _controller = null;
  }
}
