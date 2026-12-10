import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/demo_card_approval.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_approval.dart';
import 'package:kiosk/src/features/checkout/domain/card_brand.dart';
import 'package:kiosk/src/features/checkout/domain/payment_method.dart';
import 'package:kiosk/src/features/checkout/domain/payment_plan.dart';
import 'package:kiosk/src/features/checkout/domain/receipt_payment_mapper.dart';
import 'package:kiosk/src/features/printer/domain/receipt_document.dart';
import 'package:kiosk/src/features/printer/domain/receipt_layout.dart';

/// The payment block's detail rows (label → value), as the receipt lays
/// them out.
Map<String, String> _details(ReceiptPayment p) {
  final doc = ReceiptDocument(
    storeName: '',
    lines: const [],
    subtotal: p.amount,
    total: p.amount,
    timestamp: DateTime(2026, 12, 10),
    payment: p,
  );
  return {
    for (final row in buildReceiptLayout(doc).whereType<ReceiptPairRow>())
      if (row.kind == ReceiptPairKind.detail) row.start: row.end,
  };
}

/// A charged Synqpay `Transaction`, as the terminal returns it.
Map<String, dynamic> _synqpayTransaction({
  String creditTerms = 'REGULAR',
  Map<String, dynamic> extra = const {},
}) => {
  'transactionStatus': 'CAPTURED',
  'transactionTime': '2026-12-09T12:00:00.000+02:00',
  'referenceId': 'ref-1',
  'terminalId': '0881198',
  'amount': 10000,
  'totalAmount': 10000,
  'currency': 376,
  'transactionId': '24120117553208811987000',
  'authorizationNumber': '0792200',
  'rrn': '957179218   ',
  'systemTraceNumber': '01001001',
  'cardName': 'ויזה רגיל',
  'maskedPan': '458008XXXXXX3303',
  'creditTerms': creditTerms,
  'panEntryMode': 'CONTACTLESS',
  'issuer': 2,
  'brandName': 'ויזה',
  ...extra,
};

void main() {
  group('CardBrand.detect', () {
    test('reads the Hebrew brand names a terminal reports', () {
      expect(CardBrand.detect(brandName: 'ויזה'), CardBrand.visa);
      expect(CardBrand.detect(brandName: 'מאסטרקארד'), CardBrand.mastercard);
      expect(CardBrand.detect(brandName: 'ישראכרט'), CardBrand.isracard);
      expect(CardBrand.detect(brandName: 'אמריקן אקספרס'), CardBrand.amex);
      expect(CardBrand.detect(brandName: 'דיינרס'), CardBrand.diners);
      expect(CardBrand.detect(brandName: 'VISA'), CardBrand.visa);
    });

    test('falls back to the masked number\'s issuer prefix', () {
      expect(CardBrand.detect(maskedPan: '458008XXXXXX3303'), CardBrand.visa);
      expect(
        CardBrand.detect(maskedPan: '532610XXXXXX1111'),
        CardBrand.mastercard,
      );
      expect(
        CardBrand.detect(maskedPan: '222100XXXXXX1111'),
        CardBrand.mastercard,
      );
      expect(CardBrand.detect(maskedPan: '375516XXXXX1111'), CardBrand.amex);
      expect(CardBrand.detect(maskedPan: '364000XXXX1111'), CardBrand.diners);
      expect(CardBrand.detect(maskedPan: 'XXXXX1234'), isNull);
      expect(CardBrand.detect(brandName: 'מאסטרו'), isNull);
    });
  });

  group('receiptPaymentFor', () {
    test('a real Synqpay approval prints brand, last 4 and approval', () {
      final p = receiptPaymentFor(
        method: PaymentMethod.creditCard,
        amount: 100,
        approval: synqpayApproval(_synqpayTransaction()),
      );
      expect(p.method, ReceiptPaymentMethod.creditCard);
      expect(p.cardBrand, 'Visa');
      expect(p.cardLast4, '3303');
      expect(p.cardLabel, 'Visa **** 3303');
      expect(p.entryMode, ReceiptEntryMode.contactless);
      expect(p.creditTerms, ReceiptCreditTerms.regular);
      expect(p.payments, 1);
      expect(p.approvalCode, '0792200');
      expect(p.voucherNumber, '01001001');
      expect(p.terminalId, '0881198');
      expect(p.transactionUid, '24120117553208811987000');
      expect(p.isDemo, isFalse);

      final rows = _details(p);
      expect(rows.keys, [
        'Card',
        'Entry',
        'Approval code',
        'Voucher no.',
        'Terminal',
        'UID',
      ]);
      // Never more of the card number than its last four digits.
      expect(rows.values.any((v) => v.contains('458008')), isFalse);
    });

    test('interest-free payments print the terminal\'s split', () {
      final p = receiptPaymentFor(
        method: PaymentMethod.creditCard,
        amount: 100,
        plan: PaymentPlan.installments(3),
        approval: synqpayApproval(
          _synqpayTransaction(
            creditTerms: 'INSTALLMENTS',
            extra: {
              'noOtherInstallmentPayments': 2,
              'firstPayment': 3334,
              'otherPayment': 3333,
            },
          ),
        ),
      );
      expect(p.creditTerms, ReceiptCreditTerms.installments);
      expect(p.payments, 3);
      final rows = _details(p);
      expect(rows['Payments'], '3 interest-free');
      expect(rows['First payment'], 'ILS 33.34');
      expect(rows['Then 2 x'], 'ILS 33.33');
    });

    test('credit payments print their count only', () {
      final p = receiptPaymentFor(
        method: PaymentMethod.creditCard,
        amount: 600,
        approval: synqpayApproval(
          _synqpayTransaction(
            creditTerms: 'CREDIT',
            extra: {'noCreditPayments': 12},
          ),
        ),
      );
      final rows = _details(p);
      expect(rows['Credit payments'], '12');
      expect(rows.containsKey('First payment'), isFalse);
    });

    test('without an approval, falls back to the chosen plan', () {
      final p = receiptPaymentFor(
        method: PaymentMethod.creditCard,
        amount: 100,
        plan: PaymentPlan.installments(3),
      );
      expect(p.payments, 3);
      expect(p.firstPayment, 33.34);
      expect(p.otherPayment, 33.33);
      expect(p.cardLabel, isEmpty);
    });

    test('an unknown non-Latin brand is left out, not printed as ?', () {
      final p = receiptPaymentFor(
        method: PaymentMethod.creditCard,
        amount: 10,
        approval: {'brand_name': 'מאסטרו', 'masked_pan': 'XXXXXXXX1234'},
      );
      expect(p.cardBrand, isEmpty);
      expect(p.cardLabel, '**** 1234');
    });

    test('a debit card and a gift card name their method', () {
      expect(
        receiptPaymentFor(
          method: PaymentMethod.creditCard,
          amount: 10,
          approval: {'is_debit_card': true},
        ).method,
        ReceiptPaymentMethod.debitCard,
      );
      final gift = receiptPaymentFor(
        method: PaymentMethod.giftCard,
        amount: 10,
        approval: {'masked_pan': '458008XXXXXX3303'},
      );
      expect(gift.method, ReceiptPaymentMethod.giftCard);
      expect(gift.cardLabel, isEmpty);
    });
  });

  group('demoCardApproval', () {
    test('is shaped like a real approval and marked simulated', () {
      for (var seed = 0; seed < 20; seed++) {
        final a = demoCardApproval(
          amount: 250.92,
          transactionId: 'SIM-1',
          reference: 'ref-1',
          approvedAt: DateTime(2026, 12, 10, 14, 30, 5),
          random: Random(seed),
        );
        expect(a['simulated'], isTrue);
        expect(a['approval_number'], matches(RegExp(r'^\d{7}$')));
        expect(a['voucher_number'], matches(RegExp(r'^\d{8}$')));
        expect(a['masked_pan'], matches(RegExp(r'^\d{0,6}X+\d{4}$')));
        expect(
          a['shva_uid'],
          matches(RegExp('^261210143005$demoTerminalNumber\\d{4}\$')),
        );
        expect(a['merchant_reference'], 'ref-1');
        expect(DateTime.parse(a['approved_at'] as String), isA<DateTime>());
        // The backend refuses a 13–19 digit run: no card number, ever.
        for (final value in a.values) {
          expect(
            RegExp(r'(?<!\d)\d{13,19}(?!\d)').hasMatch('$value'),
            isFalse,
            reason: '$value',
          );
        }

        final p = receiptPaymentFor(
          method: PaymentMethod.creditCard,
          amount: 250.92,
          approval: a,
        );
        expect(p.isDemo, isTrue);
        expect(p.cardBrand, isNotEmpty, reason: '${a['brand_name']}');
        expect(p.cardLast4, matches(RegExp(r'^\d{4}$')));
      }
    });

    test('carries the installment split the terminal would make', () {
      final a = demoCardApproval(
        amount: 100,
        transactionId: 'SIM-1',
        plan: PaymentPlan.installments(3),
        random: Random(1),
      );
      expect(a['credit_type'], '8');
      expect(a['installments'], 3);
      expect(a['first_payment'], 33.34);
      expect(a['fixed_payment'], 33.33);
    });

    test('a seeded random gives the same approval', () {
      Map<String, dynamic> make() => demoCardApproval(
        amount: 10,
        transactionId: 'SIM-1',
        approvedAt: DateTime(2026, 12, 10),
        random: Random(42),
      );
      expect(make(), make());
    });
  });
}
