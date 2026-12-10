import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_printer_config.dart';
import 'package:kiosk/src/features/printer/data/receipt_rasterizer.dart';
import 'package:kiosk/src/features/printer/domain/printer_vendor.dart';
import 'package:kiosk/src/features/printer/domain/receipt_document.dart';
import 'package:kiosk/src/features/printer/domain/receipt_language.dart';
import 'package:kiosk/src/features/printer/domain/receipt_layout.dart';
import 'package:kiosk/src/features/printer/domain/sample_receipt.dart';
import 'package:kiosk/src/features/printer/presentation/receipt_preview.dart';

const _payment = ReceiptPayment(
  method: ReceiptPaymentMethod.creditCard,
  amount: sampleReceiptTotal,
  cardBrand: 'Visa',
  cardLast4: '3303',
  entryMode: ReceiptEntryMode.contactless,
  creditTerms: ReceiptCreditTerms.installments,
  payments: 3,
  firstPayment: 83.66,
  otherPayment: 83.63,
  approvalCode: '0792200',
  isDemo: true,
);

ReceiptDocument _sample(ReceiptLanguage language) => buildSampleReceipt(
  timestamp: DateTime(2026, 12, 10, 14, 30),
  receiptNumber: 'K12-0000001',
  payment: _payment,
  language: language,
);

/// Every text of [rows], in order.
List<String> _texts(List<ReceiptRow> rows) => [
  for (final row in rows)
    ...switch (row) {
      ReceiptTextRow(:final text) => [text],
      ReceiptPairRow(:final start, :final end) => [start, end],
      ReceiptRuleRow() => <String>[],
    },
];

void main() {
  group('layout', () {
    test('a Hebrew receipt prints Hebrew labels, ₪ and an Israeli date', () {
      final texts = _texts(buildReceiptLayout(_sample(ReceiptLanguage.hebrew)));
      expect(texts, contains('10/12/2026  14:30'));
      expect(texts, contains('קבלה מס׳ K12-0000001'));
      expect(texts, contains('סה״כ'));
      expect(texts, contains('₪250.92'));
      expect(texts, contains('-₪27.88'));
      expect(texts, contains('אמצעי תשלום'));
      expect(texts, contains('כרטיס אשראי'));
      expect(texts, contains('Visa **** 3303'));
      expect(texts, contains('ללא מגע'));
      expect(texts, contains('3 ללא ריבית'));
      expect(texts, contains('ועוד 2 תשלומים של'));
      expect(texts, contains('הדגמה - לא בוצע חיוב בכרטיס'));
      expect(texts, contains('חולצת טריקו כותנה'));
      expect(texts, contains('תודה רבה!'));
    });

    test('an English receipt keeps the ISO code for a non-latin1 symbol', () {
      final texts = _texts(
        buildReceiptLayout(_sample(ReceiptLanguage.english)),
      );
      expect(texts, contains('ILS 250.92'));
      expect(texts, contains('2026-12-10  14:30'));
      expect(texts, contains('TOTAL'));
      expect(texts.any((t) => t.contains('₪')), isFalse);
    });
  });

  test('hasRtlLetters tells Hebrew text from amounts and codes', () {
    expect(hasRtlLetters('סה״כ'), isTrue);
    expect(hasRtlLetters('3 ללא ריבית'), isTrue);
    expect(hasRtlLetters('-₪27.88'), isFalse);
    expect(hasRtlLetters('Visa **** 3303'), isFalse);
  });

  group('rasterizer', () {
    test(
      'a right-to-left row puts the label right and the value left',
      () async {
        final bitmap =
            await const ReceiptRasterizer(
              widthDots: 576,
              direction: TextDirection.rtl,
            ).render(const [
              ReceiptPairRow('סה״כ', '₪1', kind: ReceiptPairKind.amount),
            ]);
        expect(bitmap.width, 576);
        expect(bitmap.bits.length, 72 * bitmap.height);

        bool inkIn(int fromX, int toX) {
          for (var y = 0; y < bitmap.height; y++) {
            for (var x = fromX; x < toX; x++) {
              if (bitmap.isBlack(x, y)) return true;
            }
          }
          return false;
        }

        // The 4-letter label hugs the right edge, the short value the left;
        // the middle stays blank.
        expect(inkIn(476, 568), isTrue);
        expect(inkIn(8, 60), isTrue);
        expect(inkIn(200, 376), isFalse);
      },
    );

    test('renders a whole Hebrew receipt to whole-byte rows', () async {
      final bitmap = await const ReceiptRasterizer(
        widthDots: 576,
        direction: TextDirection.rtl,
      ).render(buildReceiptLayout(_sample(ReceiptLanguage.hebrew)));
      expect(bitmap.height, greaterThan(400));
      expect(bitmap.bits.any((b) => b != 0), isTrue);

      // Banded: 256 rows per GS v 0 command.
      final bytes = escPosImage(bitmap, EscPosImageCommand.rasterBitImage);
      final bands = (bitmap.height / 256).ceil();
      expect(bytes.length, bitmap.bits.length + bands * 8);
    });
  });

  testWidgets('the preview shows a Hebrew receipt right-to-left', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: ReceiptPreview(document: _sample(ReceiptLanguage.hebrew)),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('אמצעי תשלום'), findsOneWidget);
    expect(find.text('₪250.92'), findsWidgets);

    // The total's label sits right of its amount.
    final label = tester.getCenter(find.text('סה״כ'));
    final amount = tester.getCenter(find.text('₪250.92').last);
    expect(label.dx, greaterThan(amount.dx));
  });

  group('KioskPrinterConfig.language', () {
    test('reads he, and falls back to English when absent or unknown', () {
      expect(
        KioskPrinterConfig.fromJson({'language': 'he'}).language,
        ReceiptLanguage.hebrew,
      );
      expect(
        KioskPrinterConfig.fromJson(const {}).language,
        ReceiptLanguage.english,
      );
      expect(
        KioskPrinterConfig.fromJson({'language': 'xx'}).language,
        ReceiptLanguage.english,
      );
    });

    test('round-trips and reaches the runtime config', () {
      const config = KioskPrinterConfig(
        ip: '192.168.1.80',
        language: ReceiptLanguage.hebrew,
      );
      expect(config.toJson()['language'], 'he');
      expect(KioskPrinterConfig.fromJson(config.toJson()), config);
      expect(config.toPrinterConfig().language, ReceiptLanguage.hebrew);
    });
  });
}
