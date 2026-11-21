import '../../group/domain/display_currency.dart';

/// A single printed line on a receipt: a product name plus its descriptive
/// variant (size/color) and price.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    this.variant = '',
    this.barcode = '',
    required this.price,
  });

  /// Product name.
  final String name;

  /// Optional descriptive variant shown under the name, e.g. `"M · Black"`.
  final String variant;

  /// Item barcode digits, printed as text under the name (not a striped
  /// barcode symbol). Empty when the item has no barcode.
  final String barcode;

  /// Line price in the receipt's currency (major units, e.g. 19.90).
  final double price;
}

/// A fully-resolved receipt ready to render to any printer transport.
///
/// Assembled at checkout time from the session cart + kiosk store info, this is
/// the printer feature's own document model — decoupled from the payment /
/// session state so a builder can turn it into ESC/POS bytes (or, later, any
/// other format) without reaching back into UI/controllers.
class ReceiptDocument {
  const ReceiptDocument({
    required this.storeName,
    this.storeLocation = '',
    required this.lines,
    required this.subtotal,
    this.memberDiscount = 0,
    required this.total,
    this.currency = DisplayCurrency.ils,
    this.transactionId,
    this.invoiceNumber,
    this.receiptNumber,
    required this.timestamp,
    this.isExchangeSlip = false,
  });

  /// Store/branch name for the header.
  final String storeName;

  /// Optional second header line (e.g. location label/address).
  final String storeLocation;

  /// Itemized cart lines.
  final List<ReceiptLine> lines;

  /// Sum of line prices before the member discount.
  final double subtotal;

  /// Absolute member discount applied (0 when none).
  final double memberDiscount;

  /// Final amount charged.
  final double total;

  /// The group's display currency (code, symbol, name, position). Amounts are
  /// formatted via [formatAmount], which honors the symbol position.
  final DisplayCurrency currency;

  /// Approved payment reference, printed for traceability. May be null.
  final String? transactionId;

  /// The ERP's official invoice-receipt number, when the sale was recorded in
  /// the ERP before printing. Null on kiosks without an ERP, or when the ERP
  /// couldn't be reached (the sale is then posted later).
  final String? invoiceNumber;

  /// The kiosk's own receipt number (`kiosk5-20260802-000042`), printed so a
  /// receipt can always be looked up, with or without an ERP invoice.
  final String? receiptNumber;

  /// When the receipt was produced.
  final DateTime timestamp;

  /// When true this is a price-less exchange/gift slip: item lines print
  /// without prices and the totals block is suppressed.
  final bool isExchangeSlip;

  bool get hasMemberDiscount => memberDiscount > 0.005;

  int get itemCount => lines.length;

  /// Formats [value] for print. Honors the currency's prefix/suffix position.
  /// The symbol is used when it's encodable in the printer's default code page
  /// (latin1/CP437); otherwise it falls back to the ISO [DisplayCurrency.code]
  /// so an un-encodable glyph (e.g. `₪`) can never abort the print job.
  String formatAmount(double value) {
    return currency.format(
      value,
      symbolOverride: _isLatin1(currency.symbol) ? null : currency.code,
    );
  }

  /// True when every character of [s] fits in latin1 (U+0000–U+00FF), the codec
  /// the ESC/POS generator uses by default.
  static bool _isLatin1(String s) => s.runes.every((r) => r <= 0xFF);
}
