import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/printer/domain/receipt_document.dart';
import 'package:kiosk/src/features/printer/domain/sample_receipt.dart';
import 'package:kiosk/src/features/printer/presentation/receipt_preview.dart';

void main() {
  const payment = ReceiptPayment(
    method: ReceiptPaymentMethod.creditCard,
    amount: sampleReceiptTotal,
    cardBrand: 'American Express',
    cardLast4: '1234',
    entryMode: ReceiptEntryMode.contactless,
    creditTerms: ReceiptCreditTerms.installments,
    payments: 12,
    firstPayment: 20.98,
    otherPayment: 20.90,
    approvalCode: '0792200',
    voucherNumber: '01001001',
    terminalId: '0990001',
    transactionUid: '24120117553209900017000',
    isDemo: true,
  );

  testWidgets('shows the payment block without overflowing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: ReceiptPreview(
                document: buildSampleReceipt(
                  timestamp: DateTime(2026, 12, 10, 14, 30),
                  receiptNumber: 'K12-0000001',
                  payment: payment,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('PAYMENT'), findsOneWidget);
    expect(find.text('Receipt no: K12-0000001'), findsOneWidget);
    expect(find.text('American Express **** 1234'), findsOneWidget);
    expect(find.text('12 interest-free'), findsOneWidget);
    expect(find.text('24120117553209900017000'), findsOneWidget);
    expect(find.text('DEMO - NO CARD WAS CHARGED'), findsOneWidget);
  });
}
