import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../domain/payment_transaction.dart';
import '../../erp/data/erp_providers.dart';
import '../../printer/data/receipt_printer.dart';
import 'receipt_delivery_service.dart';

final Logger _log = Logger(
  printer: SimplePrinter(printTime: true, colors: false),
);

abstract class PaymentTerminal {
  Stream<PaymentTransaction> charge(double amount);
  Future<void> cancel();
}

class SimulatedPaymentTerminal implements PaymentTerminal {
  SimulatedPaymentTerminal({Random? random}) : _random = random ?? Random();

  final Random _random;
  StreamController<PaymentTransaction>? _controller;
  Timer? _scheduled;

  @override
  Stream<PaymentTransaction> charge(double amount) {
    _controller?.close();
    _scheduled?.cancel();

    final controller = StreamController<PaymentTransaction>();
    _controller = controller;

    final txnId =
        'SIM-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';

    void emit(PaymentTransaction txn) {
      if (!controller.isClosed) controller.add(txn);
    }

    void schedule(Duration delay, void Function() body) {
      _scheduled = Timer(delay, body);
    }

    emit(
      PaymentTransaction(
        status: PaymentTransactionStatus.waitingForCard,
        transactionId: txnId,
        amount: amount,
      ),
    );

    schedule(const Duration(seconds: 3), () {
      emit(
        PaymentTransaction(
          status: PaymentTransactionStatus.processing,
          transactionId: txnId,
          amount: amount,
        ),
      );

      schedule(const Duration(seconds: 2), () {
        // Stop at "approved": the post-payment receipt chain (exchange slip →
        // print/SMS delivery) is user-driven from here, orchestrated by the
        // controller, not auto-advanced by the terminal.
        emit(
          PaymentTransaction(
            status: PaymentTransactionStatus.approved,
            transactionId: txnId,
            amount: amount,
            terminalResponse: _simulatedApproval(txnId),
          ),
        );
        controller.close();
      });
    });

    return controller.stream;
  }

  /// A fake approval in the `CardApproval` canonical keys, so the ERP tender
  /// mapping runs end-to-end in development. Clearly marked as simulated.
  Map<String, dynamic> _simulatedApproval(String txnId) {
    final now = DateTime.now();
    return {
      'simulated': true,
      'transaction_id': txnId,
      'approval_number': (1000000 + _random.nextInt(8999999)).toString(),
      'voucher_number': 1 + _random.nextInt(99999),
      'masked_pan': '458000******0000',
      'issuer_code': '2',
      'acquirer_code': '2',
      'brand_name': 'VISA (SIMULATED)',
      'credit_type': '1',
      'installments': 1,
      'terminal_number': 'SIM-TERMINAL',
      'terminal_name': 'Simulated terminal',
      'approved_at': now.toIso8601String(),
    };
  }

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
        ),
      );
      await controller.close();
    }
    _controller = null;
  }

  // ignore: unused_element
  void _maybeFail(StreamController<PaymentTransaction> c, String txnId) {
    // Hook for future random-decline simulation.
    if (_random.nextDouble() < 0) {
      c.add(
        PaymentTransaction(
          status: PaymentTransactionStatus.declined,
          transactionId: txnId,
          message: 'Card declined',
        ),
      );
      c.close();
    }
  }
}

final paymentTerminalProvider = Provider<PaymentTerminal>((ref) {
  final terminal = SimulatedPaymentTerminal();
  ref.onDispose(terminal.cancel);
  return terminal;
});

class PaymentProcessController extends Notifier<PaymentTransaction> {
  StreamSubscription<PaymentTransaction>? _sub;

  @override
  PaymentTransaction build() {
    ref.onDispose(() => _sub?.cancel());
    return const PaymentTransaction();
  }

  Future<void> chargeCard(double amount) async {
    if (state.status != PaymentTransactionStatus.idle &&
        !state.isCompleted &&
        !state.isFailed) {
      return;
    }
    await _sub?.cancel();
    final terminal = ref.read(paymentTerminalProvider);
    _log.i('Payment simulation: starting for $amount');
    _sub = terminal
        .charge(amount)
        .listen(
          (txn) {
            state = txn;
            _log.d('Payment simulation: ${txn.status}');
          },
          onError: (Object e, StackTrace s) {
            _log.e('Payment simulation error', error: e, stackTrace: s);
            state = state.copyWith(
              status: PaymentTransactionStatus.error,
              message: e.toString(),
            );
          },
        );
  }

  /// Records the approved sale in the ERP before the receipt step, so the
  /// official invoice number can be printed / sent. Shows the
  /// `registeringSale` stage while posting; whatever the outcome, the shopper
  /// moves on to the receipt choice — they have paid. A sale the ERP couldn't
  /// take now stays queued in the outbox and is retried in the background.
  ///
  /// No-op unless the payment is approved and the kiosk has an ERP.
  Future<void> registerSale(String txnUuid) async {
    if (!state.isApproved) return;
    if (!ref.read(erpConnectorProvider).isEnabled) return;

    state = state.copyWith(status: PaymentTransactionStatus.registeringSale);
    final outcome = await ref
        .read(erpSyncServiceProvider)
        .syncTransaction(txnUuid);
    // Cancelled / reset while awaiting.
    if (!state.isRegisteringSale) return;
    if (!outcome.isPosted) {
      _log.w(
        'ERP: sale $txnUuid not posted at checkout '
        '(${outcome.error ?? outcome.skipped}); queued for retry',
      );
    }
    state = state.copyWith(
      status: PaymentTransactionStatus.choosingReceipt,
      invoiceNumber: outcome.documentNumber?.isNotEmpty == true
          ? outcome.documentNumber
          : null,
    );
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
            TimeoutException() => 'No response within ${receiptTimeout.inSeconds} s',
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
