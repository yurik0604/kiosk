import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../printer/data/receipt_printer.dart';
import '../../transaction/data/sale_sync_providers.dart';
import '../domain/payment_plan.dart';
import '../domain/payment_terminal.dart';
import '../domain/payment_transaction.dart';
import 'payment_recovery_service.dart';
import 'receipt_delivery_service.dart';
import 'payment_terminal_registry.dart';

final Logger _log = Logger(
  printer: SimplePrinter(printTime: true, colors: false),
);

class PaymentProcessController extends Notifier<PaymentTransaction> {
  StreamSubscription<PaymentTransaction>? _sub;

  @override
  PaymentTransaction build() {
    ref.onDispose(() => _sub?.cancel());
    return const PaymentTransaction();
  }

  /// Charges [amount] on the terminal under the merchant [reference] (the
  /// transaction record's uuid), so the outcome can be looked up — and the
  /// charge voided — if the kiosk loses track of it. [plan] is the split the
  /// shopper chose; a terminal that can't split gets a single payment.
  ///
  /// An `outcomeUnknown` status, a stream error, or a stream that ends without
  /// a final result all mean "we don't know if the card was charged": the
  /// controller then asks the terminal ([_verify]) instead of guessing.
  Future<void> chargeCard(
    double amount, {
    required String reference,
    PaymentPlan plan = PaymentPlan.single,
  }) async {
    if (state.status != PaymentTransactionStatus.idle &&
        !state.isCompleted &&
        !state.isFailed) {
      return;
    }
    await _sub?.cancel();
    // Never talk to the terminal while startup recovery is using it.
    await ref.read(paymentRecoveryServiceProvider).whenIdle();
    final terminal = ref.read(paymentTerminalProvider);
    if (plan.isSplit && !terminal.capabilities.canSplitPayments) {
      _log.w(
        'Payment: this terminal can\'t split payments — charging $plan once',
      );
      plan = PaymentPlan.single;
    }
    _log.i('Payment: charging $amount as $plan (ref $reference)');

    var settled = false;
    void unknown(String why) {
      if (settled) return;
      settled = true;
      _log.w('Payment: outcome unknown for $reference ($why) — verifying');
      unawaited(_verify(reference, amount));
    }

    _sub = terminal
        .charge(amount, reference: reference, plan: plan)
        .listen(
          (txn) {
            if (settled) return;
            if (txn.status == PaymentTransactionStatus.outcomeUnknown) {
              state = txn;
              unknown(txn.message ?? 'terminal reported unknown outcome');
              return;
            }
            state = txn;
            if (txn.isApproved || txn.isFailed) settled = true;
            _log.d('Payment: ${txn.status}');
          },
          onError: (Object e, StackTrace s) {
            _log.e('Payment: terminal stream error', error: e, stackTrace: s);
            unknown('stream error: $e');
          },
          onDone: () {
            if (!settled) unknown('terminal stream ended without a result');
          },
        );
  }

  /// Asks the terminal what happened to the charge with [reference]:
  /// charged → continue as approved; not charged → declined (the shopper may
  /// retry); still unknown → `needsAttention` (the shopper must not pay again;
  /// staff resolve it).
  Future<void> _verify(String reference, double amount) async {
    state = PaymentTransaction(
      status: PaymentTransactionStatus.verifyingPayment,
      transactionId: state.transactionId,
      amount: amount,
    );
    final result = await ref
        .read(paymentRecoveryServiceProvider)
        .verify(reference);
    if (!state.isVerifying) return; // reset while awaiting
    _log.i('Payment: verification of $reference → ${result.status.name}');
    switch (result.status) {
      case TerminalLookupStatus.approved:
        state = PaymentTransaction(
          status: PaymentTransactionStatus.approved,
          transactionId: state.transactionId,
          amount: amount,
          terminalResponse: result.terminalResponse,
        );
      case TerminalLookupStatus.declined:
      case TerminalLookupStatus.notFound:
        state = PaymentTransaction(
          status: PaymentTransactionStatus.declined,
          transactionId: state.transactionId,
          amount: amount,
        );
      case TerminalLookupStatus.unavailable:
        state = PaymentTransaction(
          status: PaymentTransactionStatus.needsAttention,
          transactionId: state.transactionId,
          amount: amount,
          message: result.message ?? 'payment outcome could not be verified',
        );
    }
  }

  /// Reports the approved sale to the backend right away, without waiting for
  /// the answer: the shopper goes straight on to the receipt. The report was
  /// queued atomically with the approval, so a failed send loses nothing — the
  /// background worker keeps sending it. The backend gets the ERP invoice from
  /// there; the kiosk doesn't wait for it.
  ///
  /// No-op unless the payment is approved.
  void registerSale(String txnUuid) {
    if (!state.isApproved) return;
    unawaited(ref.read(saleSyncServiceProvider).syncNow(txnUuid));
  }

  /// Longest a print / SMS delivery may take before it counts as failed, so a
  /// missing or hung printer never leaves the shopper on the printing screen.
  static const receiptTimeout = Duration(seconds: 20);

  /// Runs the chosen delivery: shows the matching in-flight status
  /// (printingReceipt / sendingSms), awaits the delivery service, then
  /// completes. This is the tail of the post-payment handler chain — the point
  /// where the receipt (and optional exchange slip) is actually produced.
  ///
  /// A delivery that fails or exceeds [receiptTimeout] moves to
  /// [PaymentTransactionStatus.receiptFailed] instead of completing; from there
  /// it may be run again (same or other delivery) or skipped with
  /// [skipReceipt]. Returns whether the receipt was delivered.
  Future<bool> deliverReceipt(
    ReceiptJob job, {
    required ReceiptDelivery delivery,
  }) async {
    // Guard: only valid once payment is approved / while choosing, or to retry
    // a failed delivery.
    if (!state.isChoosingReceipt &&
        !state.isApproved &&
        !state.isReceiptFailed) {
      return false;
    }

    final service = ref.read(receiptDeliveryServiceProvider);
    try {
      switch (delivery) {
        case ReceiptDelivery.print:
          state = state.copyWith(
            status: PaymentTransactionStatus.printingReceipt,
          );
          await service.printDocuments(job).timeout(receiptTimeout);
        case ReceiptDelivery.sms:
          state = state.copyWith(status: PaymentTransactionStatus.sendingSms);
          await service.sendSms(job).timeout(receiptTimeout);
      }
    } catch (e) {
      _log.w('Receipt ${delivery.name} failed: $e');
      // The delivery may have been cancelled/reset while awaiting.
      if (state.isDelivering) {
        state = state.copyWith(
          status: PaymentTransactionStatus.receiptFailed,
          message: switch (e) {
            ReceiptPrintException(:final message) => message,
            TimeoutException() =>
              'No response within ${receiptTimeout.inSeconds} s',
            _ => e.toString(),
          },
        );
      }
      return false;
    }
    // The delivery may have been cancelled/reset while awaiting.
    if (!state.isDelivering) return false;
    state = state.copyWith(status: PaymentTransactionStatus.completed);
    return true;
  }

  /// The shopper goes on without a receipt after a failed delivery — the sale
  /// completes as usual.
  void skipReceipt() {
    if (!state.isReceiptFailed) return;
    _log.i('Receipt skipped after a failed delivery');
    state = state.copyWith(status: PaymentTransactionStatus.completed);
  }

  Future<void> cancel() async {
    await _sub?.cancel();
    _sub = null;
    await ref.read(paymentTerminalProvider).cancel();
    state = const PaymentTransaction();
  }

  void reset() {
    _sub?.cancel();
    _sub = null;
    state = const PaymentTransaction();
  }
}

final paymentProcessControllerProvider =
    NotifierProvider<PaymentProcessController, PaymentTransaction>(
      PaymentProcessController.new,
    );
