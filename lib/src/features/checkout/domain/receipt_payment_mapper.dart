import '../../printer/domain/receipt_document.dart';
import 'card_brand.dart';
import 'payment_method.dart';
import 'payment_plan.dart';

/// The receipt's payment block for a payment of [amount] by [method], from
/// the terminal's [approval] in the canonical approval keys (see the
/// backend's `pos/card_approval.py`: `masked_pan`, `brand_name`,
/// `approval_number`, …; plus the adapters' `pan_entry_mode`, `shva_uid`,
/// `simulated`).
///
/// What the terminal reports wins over what the kiosk asked for: the
/// payments split comes from the approval's `installments` / `credit_type`,
/// falling back to [plan] only when the terminal didn't say.
///
/// Only the card's last four digits are kept. Values that aren't plain Latin
/// (a Hebrew brand name the brand table doesn't know) are left out, so the
/// English (latin1) receipt never prints them as `?`.
ReceiptPayment receiptPaymentFor({
  required PaymentMethod method,
  required double amount,
  PaymentPlan plan = PaymentPlan.single,
  Map<String, dynamic>? approval,
}) {
  final a = approval ?? const <String, dynamic>{};
  String text(String key) {
    final value = a[key];
    return value == null ? '' : '$value'.trim();
  }

  int? integer(String key) => switch (a[key]) {
    final num n => n.toInt(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };
  double? money(String key) => switch (a[key]) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s.trim()),
    _ => null,
  };

  final terms = switch (text('credit_type')) {
    '8' => ReceiptCreditTerms.installments,
    '6' => ReceiptCreditTerms.credit,
    '' => switch (plan.kind) {
      PaymentPlanKind.single => ReceiptCreditTerms.regular,
      PaymentPlanKind.installments => ReceiptCreditTerms.installments,
      PaymentPlanKind.credit => ReceiptCreditTerms.credit,
    },
    _ => ReceiptCreditTerms.regular,
  };
  final payments = terms == ReceiptCreditTerms.regular
      ? 1
      : (integer('installments') ?? plan.payments);

  double? firstPayment = money('first_payment');
  double? otherPayment = money('fixed_payment');
  if (terms == ReceiptCreditTerms.installments &&
      payments > 1 &&
      (firstPayment == null || otherPayment == null)) {
    // The terminal didn't say: the split it makes is known (see splitMinor).
    final split = PaymentPlan.installments(
      payments.clamp(2, PaymentPlan.maxPayments),
    ).splitMinor((amount * 100).round());
    firstPayment ??= split.first / 100;
    otherPayment ??= split.other / 100;
  }

  final maskedPan = text('masked_pan');
  final brandName = text('brand_name');
  final brand = CardBrand.detect(brandName: brandName, maskedPan: maskedPan);
  final isCard = method == PaymentMethod.creditCard;

  return ReceiptPayment(
    method: switch (method) {
      PaymentMethod.giftCard => ReceiptPaymentMethod.giftCard,
      PaymentMethod.creditCard when a['is_debit_card'] == true =>
        ReceiptPaymentMethod.debitCard,
      PaymentMethod.creditCard => ReceiptPaymentMethod.creditCard,
    },
    amount: amount,
    cardBrand: isCard ? (brand?.brandName ?? _latinOrEmpty(brandName)) : '',
    cardLast4: isCard ? _last4(maskedPan) : '',
    entryMode: _entryMode(text('pan_entry_mode')),
    creditTerms: terms,
    payments: payments,
    firstPayment: payments > 1 ? firstPayment : null,
    otherPayment: payments > 1 ? otherPayment : null,
    approvalCode: _latinOrEmpty(text('approval_number')),
    voucherNumber: _latinOrEmpty(text('voucher_number')),
    terminalId: _latinOrEmpty(text('terminal_number')),
    transactionUid: _latinOrEmpty(text('shva_uid')),
    isDemo: a['simulated'] == true,
  );
}

/// The last four digits of a masked card number (`458008XXXXXX3303` →
/// `3303`); empty unless it ends in four digits.
String _last4(String maskedPan) =>
    RegExp(r'(\d{4})$').firstMatch(maskedPan)?.group(1) ?? '';

/// The terminal's card-entry mode (Synqpay `panEntryMode`); null when
/// unknown.
ReceiptEntryMode? _entryMode(String raw) {
  final mode = raw.toUpperCase();
  if (mode.isEmpty) return null;
  if (mode.contains('CONTACTLESS') || mode.contains('NFC')) {
    return ReceiptEntryMode.contactless;
  }
  if (mode.contains('CHIP') || mode.contains('EMV') || mode.contains('ICC')) {
    return ReceiptEntryMode.chip;
  }
  if (mode.contains('MAG') || mode.contains('SWIPE')) {
    return ReceiptEntryMode.swipe;
  }
  if (mode.contains('MANUAL') || mode.contains('KEY')) {
    return ReceiptEntryMode.manual;
  }
  return null;
}

/// [s] when every character is printable latin1, else empty.
String _latinOrEmpty(String s) =>
    s.runes.every((r) => r >= 0x20 && r <= 0xFF) ? s : '';
