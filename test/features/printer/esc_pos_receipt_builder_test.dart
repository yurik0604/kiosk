import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/group/domain/display_currency.dart';
import 'package:kiosk/src/features/printer/data/esc_pos_receipt_builder.dart';
import 'package:kiosk/src/features/printer/domain/printer_vendor.dart';
import 'package:kiosk/src/features/printer/domain/receipt_document.dart';

/// Decodes an ESC/POS byte stream back to its printable text (latin1) so tests
/// can assert content without pinning exact control-byte sequences.
String _printableText(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    // Keep printable ASCII + common separators; drop ESC/POS control bytes.
    if (b >= 0x20 && b < 0x7F) {
      sb.writeCharCode(b);
    } else if (b == 0x0A) {
      sb.write('\n');
    }
  }
  return sb.toString();
}

void main() {
  // CapabilityProfile.load() reads the package's bundled asset via rootBundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  final timestamp = DateTime(2026, 7, 27, 14, 30);

  ReceiptDocument doc({bool exchangeSlip = false, double discount = 0}) {
    return ReceiptDocument(
      storeName: 'Downtown Store',
      storeLocation: 'DT-01',
      lines: const [
        ReceiptLine(
            name: 'Cotton Tee',
            variant: 'M · Black',
            barcode: '7290011234567',
            price: 49.90),
        ReceiptLine(
            name: 'Denim Jacket',
            variant: 'L · Blue',
            barcode: '7290011234574',
            price: 199.00),
      ],
      subtotal: 248.90,
      memberDiscount: discount,
      total: 248.90 - discount,
      currency: const DisplayCurrency(
        code: 'ILS',
        symbol: '₪',
        position: CurrencyPosition.prefix,
      ),
      transactionId: 'SIM-ABC123',
      timestamp: timestamp,
      isExchangeSlip: exchangeSlip,
    );
  }

  test('builds a non-empty itemized receipt with store, items and total',
      () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.snbcBtpS80);
    final bytes = builder.build(doc());
    final text = _printableText(bytes);

    expect(bytes, isNotEmpty);
    expect(text, contains('Downtown Store'));
    expect(text, contains('Cotton Tee'));
    expect(text, contains('Denim Jacket'));
    expect(text, contains('TOTAL'));
    expect(text, contains('ILS 248.90'));
    expect(text, contains('SIM-ABC123'));
    expect(text, contains('Thank you'));
  });

  test('item barcode digits print under the name', () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.snbcBtpS80);
    final lines = _printableText(builder.build(doc())).split('\n');

    // Each barcode prints on its own sub-line right after its item name.
    final nameIdx = lines.indexWhere((l) => l.contains('Cotton Tee'));
    expect(nameIdx, isNonNegative);
    // The barcode appears within the item block (name, then variant, then
    // barcode) — before the next item.
    final denimIdx = lines.indexWhere((l) => l.contains('Denim Jacket'));
    final barcodeIdx =
        lines.indexWhere((l) => l.contains('7290011234567'), nameIdx);
    expect(barcodeIdx, inInclusiveRange(nameIdx + 1, denimIdx - 1));
  });

  test('non-latin1 text (e.g. Hebrew) is sanitized, never crashes the print',
      () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.snbcBtpS80);
    final hebrew = ReceiptDocument(
      storeName: 'חנות המרכז', // Hebrew store name
      lines: const [ReceiptLine(name: 'חולצה', price: 49.90)],
      subtotal: 49.90,
      total: 49.90,
      timestamp: timestamp,
    );

    // The bug this guards: latin1 encoding throws on U+05xx / ₪. Building must
    // succeed and substitute '?' for the unrepresentable glyphs.
    late final List<int> bytes;
    expect(() => bytes = builder.build(hebrew), returnsNormally);
    expect(bytes, isNotEmpty);
    expect(_printableText(bytes), contains('ILS 49.90'));
  });

  test('member discount adds a subtotal + discount line', () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.snbcBtpS80);
    final text = _printableText(builder.build(doc(discount: 24.89)));

    expect(text, contains('Subtotal'));
    expect(text, contains('Member discount'));
    expect(text, contains('-')); // discount is negative
    expect(text, contains('224.01')); // 248.90 - 24.89
  });

  test('latin1-safe symbol (e.g. \$) prints as the symbol, honoring position',
      () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.snbcBtpS80);
    final usd = ReceiptDocument(
      storeName: 'Store',
      lines: const [ReceiptLine(name: 'Item', price: 10)],
      subtotal: 10,
      total: 10,
      currency: const DisplayCurrency(
        code: 'USD',
        symbol: r'$',
        position: CurrencyPosition.prefix,
      ),
      timestamp: timestamp,
    );
    final text = _printableText(builder.build(usd));
    // Single-char latin1 symbol hugs the number: $10.00 (not the code).
    expect(text, contains(r'$10.00'));
    expect(text, isNot(contains('USD')));
  });

  test('suffix position places the currency after the amount', () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.snbcBtpS80);
    final suffix = ReceiptDocument(
      storeName: 'Store',
      lines: const [ReceiptLine(name: 'Item', price: 10)],
      subtotal: 10,
      total: 10,
      currency: const DisplayCurrency(
        code: 'SEK',
        symbol: 'kr',
        position: CurrencyPosition.suffix,
      ),
      timestamp: timestamp,
    );
    final text = _printableText(builder.build(suffix));
    // Multi-char symbol separated by a space, after the amount: 10.00 kr.
    expect(text, contains('10.00 kr'));
  });

  test('exchange slip omits prices and the totals block', () async {
    final builder =
        await EscPosReceiptBuilder.forVendor(PrinterVendor.escPosGeneric);
    final text = _printableText(builder.build(doc(exchangeSlip: true)));

    expect(text, contains('EXCHANGE SLIP'));
    expect(text, contains('Cotton Tee'));
    // No prices / totals on a gift receipt.
    expect(text, isNot(contains('49.90')));
    expect(text, isNot(contains('TOTAL')));
    expect(text, contains('Present this slip for exchanges')); // footer line
  });
}
