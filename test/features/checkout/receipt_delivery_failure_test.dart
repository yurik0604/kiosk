import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/payment_process_controller.dart';
import 'package:kiosk/src/features/checkout/data/receipt_delivery_service.dart';
import 'package:kiosk/src/features/checkout/domain/payment_transaction.dart';
import 'package:kiosk/src/features/printer/data/receipt_printer.dart';
import 'package:kiosk/src/features/printer/domain/receipt_document.dart';

/// Payment already approved — the receipt step is next.
class _ApprovedPayment extends PaymentProcessController {
  @override
  PaymentTransaction build() => const PaymentTransaction(
    status: PaymentTransactionStatus.approved,
    amount: 42,
  );
}

/// A delivery service whose print / SMS outcome the test scripts.
class _ScriptedDelivery implements ReceiptDeliveryService {
  Future<void> Function() onPrint = () async {};
  Future<void> Function() onSms = () async {};
  final List<String> calls = [];

  @override
  Future<void> printDocuments(ReceiptJob job) {
    calls.add('print');
    return onPrint();
  }

  @override
  Future<void> sendSms(ReceiptJob job) {
    calls.add('sms ${job.phone}');
    return onSms();
  }
}

ReceiptJob _job({String? phone}) => ReceiptJob(
  transactionId: 'T-1',
  amount: 42,
  phone: phone,
  receipt: ReceiptDocument(
    storeName: 'Store',
    lines: const [],
    subtotal: 42,
    total: 42,
    timestamp: DateTime(2026, 11, 30),
  ),
);

void main() {
  late _ScriptedDelivery delivery;
  late ProviderContainer container;

  PaymentProcessController controller() =>
      container.read(paymentProcessControllerProvider.notifier);
  PaymentTransaction state() =>
      container.read(paymentProcessControllerProvider);

  setUp(() {
    delivery = _ScriptedDelivery();
    container = ProviderContainer(
      overrides: [
        paymentProcessControllerProvider.overrideWith(_ApprovedPayment.new),
        receiptDeliveryServiceProvider.overrideWithValue(delivery),
      ],
    );
    addTearDown(container.dispose);
  });

  test('a printed receipt completes the sale', () async {
    final delivered = await controller().deliverReceipt(
      _job(),
      delivery: ReceiptDelivery.print,
    );
    expect(delivered, isTrue);
    expect(state().status, PaymentTransactionStatus.completed);
  });

  test('a printer error moves to receipt-failed instead of hanging', () async {
    delivery.onPrint = () async => throw const ReceiptPrintException(
      'Could not reach the printer at 192.168.1.80:9100',
    );

    final delivered = await controller().deliverReceipt(
      _job(),
      delivery: ReceiptDelivery.print,
    );

    expect(delivered, isFalse);
    expect(state().status, PaymentTransactionStatus.receiptFailed);
    expect(state().isReceiptFailed, isTrue);
    expect(state().message, 'Could not reach the printer at 192.168.1.80:9100');
  });

  testWidgets('a printer that never answers fails after the timeout', (
    tester,
  ) async {
    delivery.onPrint = () => Completer<void>().future; // hangs forever

    bool? delivered;
    unawaited(
      controller()
          .deliverReceipt(_job(), delivery: ReceiptDelivery.print)
          .then((v) => delivered = v),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(state().status, PaymentTransactionStatus.printingReceipt);

    await tester.pump(PaymentProcessController.receiptTimeout);
    expect(delivered, isFalse);
    expect(state().status, PaymentTransactionStatus.receiptFailed);
    expect(state().message, contains('No response'));
  });

  test('after a failed print the receipt can be sent by SMS instead', () async {
    delivery.onPrint = () async =>
        throw const ReceiptPrintException('Printer not ready');
    await controller().deliverReceipt(_job(), delivery: ReceiptDelivery.print);

    final delivered = await controller().deliverReceipt(
      _job(phone: '0501234567'),
      delivery: ReceiptDelivery.sms,
    );

    expect(delivered, isTrue);
    expect(delivery.calls, ['print', 'sms 0501234567']);
    expect(state().status, PaymentTransactionStatus.completed);
  });

  test('a failed SMS can be retried', () async {
    var attempts = 0;
    delivery.onSms = () async {
      if (++attempts == 1) throw StateError('gateway down');
    };
    await controller().deliverReceipt(
      _job(phone: '0501234567'),
      delivery: ReceiptDelivery.sms,
    );
    expect(state().status, PaymentTransactionStatus.receiptFailed);

    await controller().deliverReceipt(
      _job(phone: '0501234567'),
      delivery: ReceiptDelivery.sms,
    );
    expect(state().status, PaymentTransactionStatus.completed);
  });

  test('the shopper can continue without a receipt', () async {
    delivery.onPrint = () async =>
        throw const ReceiptPrintException('Printer not ready');
    await controller().deliverReceipt(_job(), delivery: ReceiptDelivery.print);

    controller().skipReceipt();
    expect(state().status, PaymentTransactionStatus.completed);
  });

  test('skipping is only possible after a failed delivery', () {
    controller().skipReceipt();
    expect(state().status, PaymentTransactionStatus.approved);
  });
}
