import '../../group/domain/display_currency.dart';
import 'receipt_language.dart';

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

/// How the receipt's total was paid, as printed in its payment block.
enum ReceiptPaymentMethod { creditCard, debitCard, giftCard }

/// How a card charge was split (Shva credit terms), as the terminal did it.
enum ReceiptCreditTerms {
  /// One payment.
  regular,

  /// Interest-free payments the store split ("תשלומים").
  installments,

  /// Credit payments the card company splits, with its interest ("קרדיט").
  credit,
}

/// How the terminal read the card.
enum ReceiptEntryMode { contactless, chip, swipe, manual }

/// The payment block of a receipt: what paid the total and the card
/// approval's details, as card receipts customarily show them. Its labels are
/// the receipt language's (see `ReceiptStrings`); this holds only the data.
///
/// Holds only what may be printed for the shopper: the card's last four
/// digits, never more of its number (PCI DSS 3.4) — no expiry, no holder
/// name.
class ReceiptPayment {
  const ReceiptPayment({
    required this.method,
    required this.amount,
    this.cardBrand = '',
    this.cardLast4 = '',
    this.entryMode,
    this.creditTerms = ReceiptCreditTerms.regular,
    this.payments = 1,
    this.firstPayment,
    this.otherPayment,
    this.approvalCode = '',
    this.voucherNumber = '',
    this.terminalId = '',
    this.transactionUid = '',
    this.isDemo = false,
  });

  final ReceiptPaymentMethod method;

  /// The amount this method paid (the receipt's total for a single tender).
  final double amount;

  /// The card's brand, e.g. `Visa`; empty when unknown.
  final String cardBrand;

  /// The card number's last four digits; empty when unknown.
  final String cardLast4;

  /// How the card was read; null when unknown.
  final ReceiptEntryMode? entryMode;

  final ReceiptCreditTerms creditTerms;

  /// Number of payments, the first included (1 for a regular charge).
  final int payments;

  /// The first interest-free payment (it takes the agorot that don't divide).
  final double? firstPayment;

  /// Each later interest-free payment.
  final double? otherPayment;

  /// The issuer's authorization number.
  final String approvalCode;

  /// The terminal's voucher / trace number.
  final String voucherNumber;

  /// The terminal's number at the card company.
  final String terminalId;

  /// The card network's id of the transaction (Shva's UID).
  final String transactionUid;

  /// Made by the simulated terminal: no money moved. Printed as such so a
  /// demo receipt can never pass for a real one.
  final bool isDemo;

  bool get isSplit => payments > 1;

  /// The card brand and masked number when known, e.g. `Visa **** 3303`.
  String get cardLabel => [
    if (cardBrand.isNotEmpty) cardBrand,
    if (cardLast4.isNotEmpty) '**** $cardLast4',
  ].join(' ');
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
    this.receiptNumber,
    required this.timestamp,
    this.isExchangeSlip = false,
    this.payment,
    this.language = ReceiptLanguage.english,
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

  /// The kiosk's own receipt number (`K12-0000042`), from its till series.
  /// The receipt prints right after payment; the ERP invoice follows later.
  final String? receiptNumber;

  /// When the receipt was produced.
  final DateTime timestamp;

  /// When true this is a price-less exchange/gift slip: item lines print
  /// without prices and the totals block is suppressed.
  final bool isExchangeSlip;

  /// How the total was paid; null when unknown. Never printed on an
  /// exchange slip (it carries no amounts).
  final ReceiptPayment? payment;

  /// The language the receipt prints in.
  final ReceiptLanguage language;

  /// The payment block to print: none on an exchange slip.
  ReceiptPayment? get printedPayment => isExchangeSlip ? null : payment;

  bool get hasMemberDiscount => memberDiscount > 0.005;

  int get itemCount => lines.length;

  /// Formats [value] for print. Honors the currency's prefix/suffix position.
  /// The symbol is used when the receipt prints as an image (any glyph
  /// prints) or the symbol is encodable in the printer's default code page
  /// (latin1/CP437); otherwise it falls back to the ISO [DisplayCurrency.code]
  /// so an un-encodable glyph (e.g. `₪`) can never abort the print job.
  String formatAmount(double value) {
    final symbolPrints = language.printsAsImage || _isLatin1(currency.symbol);
    return currency.format(
      value,
      symbolOverride: symbolPrints ? null : currency.code,
    );
  }

  /// True when every character of [s] fits in latin1 (U+0000–U+00FF), the codec
  /// the ESC/POS generator uses by default.
  static bool _isLatin1(String s) => s.runes.every((r) => r <= 0xFF);
}
