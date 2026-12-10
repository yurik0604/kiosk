import 'receipt_document.dart';
import 'receipt_language.dart';

/// The fixed text a receipt prints, in one [ReceiptLanguage].
///
/// Kept with the printer rather than in the app's ARB files: the receipt's
/// language is a per-kiosk printer setting, independent of the shopper's UI
/// language, and is resolved where there is no `BuildContext` (the print
/// job). The English strings must stay latin1 (the printer's text mode).
class ReceiptStrings {
  const ReceiptStrings._({
    required this.datePattern,
    required this.exchangeSlip,
    required this.receiptNo,
    required this.subtotal,
    required this.memberDiscount,
    required this.total,
    required this.payment,
    required this.creditCard,
    required this.debitCard,
    required this.giftCard,
    required this.card,
    required this.entry,
    required this.contactless,
    required this.chip,
    required this.swipe,
    required this.manual,
    required this.payments,
    required this.interestFree,
    required this.creditPayments,
    required this.firstPayment,
    required this.thenPayments,
    required this.approvalCode,
    required this.voucherNo,
    required this.terminal,
    required this.uid,
    required this.demo,
    required this.ref,
    required this.thankYou,
    required this.slipFooter,
  });

  static ReceiptStrings of(ReceiptLanguage language) => switch (language) {
    ReceiptLanguage.english => _english,
    ReceiptLanguage.hebrew => _hebrew,
  };

  /// `intl` pattern of the date line.
  final String datePattern;
  final String exchangeSlip;

  /// Precedes the receipt number.
  final String receiptNo;
  final String subtotal;
  final String memberDiscount;
  final String total;

  /// Heads the payment block.
  final String payment;
  final String creditCard;
  final String debitCard;
  final String giftCard;
  final String card;

  /// How the card was read (the entry mode's label).
  final String entry;
  final String contactless;
  final String chip;
  final String swipe;
  final String manual;
  final String payments;

  /// The value of [payments] for [n] interest-free payments.
  final String Function(int n) interestFree;
  final String creditPayments;
  final String firstPayment;

  /// Labels each of the [n] payments after the first.
  final String Function(int n) thenPayments;
  final String approvalCode;
  final String voucherNo;
  final String terminal;
  final String uid;

  /// Printed on a demo (simulated) payment.
  final String demo;

  /// Precedes the payment reference.
  final String ref;
  final String thankYou;

  /// Closes an exchange slip.
  final String slipFooter;

  String method(ReceiptPaymentMethod method) => switch (method) {
    ReceiptPaymentMethod.creditCard => creditCard,
    ReceiptPaymentMethod.debitCard => debitCard,
    ReceiptPaymentMethod.giftCard => giftCard,
  };

  String entryMode(ReceiptEntryMode mode) => switch (mode) {
    ReceiptEntryMode.contactless => contactless,
    ReceiptEntryMode.chip => chip,
    ReceiptEntryMode.swipe => swipe,
    ReceiptEntryMode.manual => manual,
  };

  static final _english = ReceiptStrings._(
    datePattern: 'yyyy-MM-dd  HH:mm',
    exchangeSlip: 'EXCHANGE SLIP',
    receiptNo: 'Receipt no:',
    subtotal: 'Subtotal',
    memberDiscount: 'Member discount',
    total: 'TOTAL',
    payment: 'PAYMENT',
    creditCard: 'Credit card',
    debitCard: 'Debit card',
    giftCard: 'Gift card',
    card: 'Card',
    entry: 'Entry',
    contactless: 'Contactless',
    chip: 'Chip',
    swipe: 'Swipe',
    manual: 'Manual entry',
    payments: 'Payments',
    interestFree: (n) => '$n interest-free',
    creditPayments: 'Credit payments',
    firstPayment: 'First payment',
    thenPayments: (n) => 'Then $n x',
    approvalCode: 'Approval code',
    voucherNo: 'Voucher no.',
    terminal: 'Terminal',
    uid: 'UID',
    demo: 'DEMO - NO CARD WAS CHARGED',
    ref: 'Ref:',
    thankYou: 'Thank you!',
    slipFooter: 'Present this slip for exchanges',
  );

  static final _hebrew = ReceiptStrings._(
    datePattern: 'dd/MM/yyyy  HH:mm',
    exchangeSlip: 'תעודת החלפה',
    receiptNo: 'קבלה מס׳',
    subtotal: 'סכום ביניים',
    memberDiscount: 'הנחת מועדון',
    total: 'סה״כ',
    payment: 'אמצעי תשלום',
    creditCard: 'כרטיס אשראי',
    debitCard: 'כרטיס חיוב מיידי',
    giftCard: 'כרטיס מתנה',
    card: 'כרטיס',
    entry: 'אופן קריאה',
    contactless: 'ללא מגע',
    chip: 'שבב',
    swipe: 'פס מגנטי',
    manual: 'הקלדה ידנית',
    payments: 'תשלומים',
    interestFree: (n) => '$n ללא ריבית',
    creditPayments: 'תשלומי קרדיט',
    firstPayment: 'תשלום ראשון',
    thenPayments: (n) => n == 1 ? 'ועוד תשלום של' : 'ועוד $n תשלומים של',
    approvalCode: 'מס׳ אישור',
    voucherNo: 'מס׳ שובר',
    terminal: 'מס׳ מסוף',
    uid: 'UID',
    demo: 'הדגמה - לא בוצע חיוב בכרטיס',
    ref: 'אסמכתא:',
    thankYou: 'תודה רבה!',
    slipFooter: 'יש להציג תעודה זו בעת החלפה',
  );
}
