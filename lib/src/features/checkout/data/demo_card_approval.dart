import 'dart:math';

import '../domain/payment_plan.dart';

/// A card a demo approval is made for, as an Israeli terminal reports it:
/// the brand and card names in Hebrew, Shva's issuer / acquirer codes, and
/// the masked number's shape (BIN + `X`s + last four).
class _DemoCard {
  const _DemoCard({
    required this.bin,
    required this.panLength,
    required this.brandName,
    required this.cardName,
    required this.issuerCode,
    required this.issuerName,
    this.isDebit = false,
  });

  /// Issuer prefix kept unmasked; empty for a private-label card.
  final String bin;
  final int panLength;
  final String brandName;
  final String cardName;

  /// Shva's issuer (מנפיק) code; the acquirer (סולק) is the same company.
  final String issuerCode;
  final String issuerName;
  final bool isDebit;
}

/// Shaped on real approvals (the Synqpay terminal's `Transaction`).
const _demoCards = [
  _DemoCard(
    bin: '458008',
    panLength: 16,
    brandName: 'ויזה',
    cardName: 'ויזה רגיל',
    issuerCode: '2',
    issuerName: 'כאל',
  ),
  _DemoCard(
    bin: '532610',
    panLength: 16,
    brandName: 'מאסטרקארד',
    cardName: 'מאסטרקארד מקס',
    issuerCode: '6',
    issuerName: 'מקס',
  ),
  _DemoCard(
    bin: '',
    panLength: 9,
    brandName: 'ישראכרט',
    cardName: 'ישראכרט',
    issuerCode: '1',
    issuerName: 'ישראכרט',
  ),
  _DemoCard(
    bin: '375516',
    panLength: 15,
    brandName: 'אמריקן אקספרס',
    cardName: 'אמריקן אקספרס',
    issuerCode: '4',
    issuerName: 'אמריקן אקספרס',
  ),
  _DemoCard(
    bin: '427316',
    panLength: 16,
    brandName: 'ויזה',
    cardName: 'ויזה דביט',
    issuerCode: '2',
    issuerName: 'כאל',
    isDebit: true,
  ),
];

/// The demo terminal's number at the card company (not a real terminal's).
const demoTerminalNumber = '0990001';

/// A demo card approval for [amount] split by [plan], in the canonical
/// approval keys plus the vendor keys a real terminal adapter adds
/// (`shva_uid`, `rrn`, `pan_entry_mode`, …) — so everything downstream (the
/// receipt, the ERP tender mapping, the transaction log) sees the shape of a
/// real sale. Marked `simulated: true`: no money moved, and the receipt says
/// so.
///
/// The card, its last four digits and the approval numbers are drawn from
/// [random]; pass a seeded one for a stable result.
Map<String, dynamic> demoCardApproval({
  required double amount,
  required String transactionId,
  PaymentPlan plan = PaymentPlan.single,
  String? reference,
  DateTime? approvedAt,
  Random? random,
}) {
  final rnd = random ?? Random();
  final card = _demoCards[rnd.nextInt(_demoCards.length)];
  final at = approvedAt ?? DateTime.now();
  String digits(int n) => List.generate(n, (_) => rnd.nextInt(10)).join();

  final last4 = digits(4);
  final maskedPan =
      card.bin + 'X' * (card.panLength - card.bin.length - 4) + last4;
  // Shva's UID: yyMMddHHmmss + terminal number + a 4-digit sequence.
  final uid = '${_stamp(at)}$demoTerminalNumber${digits(4)}';
  final split = plan.splitMinor((amount * 100).round());

  return {
    'simulated': true,
    'vendor': 'simulator',
    // Canonical keys (backend pos/card_approval.py).
    'approval_number': digits(7),
    'voucher_number': digits(8),
    'masked_pan': maskedPan,
    'brand_name': card.brandName,
    'issuer_code': card.issuerCode,
    'acquirer_code': card.issuerCode,
    // Shva credit types, as a real terminal reports them.
    'credit_type': switch (plan.kind) {
      PaymentPlanKind.single => '1',
      PaymentPlanKind.credit => '6',
      PaymentPlanKind.installments => '8',
    },
    'installments': plan.payments,
    if (plan.kind == PaymentPlanKind.installments) ...{
      'first_payment': split.first / 100,
      'fixed_payment': split.other / 100,
    },
    'terminal_number': demoTerminalNumber,
    'terminal_name': 'Demo terminal',
    'approved_at': _isoWithOffset(at),
    'merchant_reference': ?reference,
    'transaction_id': transactionId,
    // What a real adapter adds for audit and the card slip.
    'shva_uid': uid,
    'rrn': digits(12),
    'transaction_status': 'CAPTURED',
    'transaction_type': 'SALE',
    'pan_entry_mode': rnd.nextInt(4) == 0 ? 'CHIP' : 'CONTACTLESS',
    'card_name': card.cardName,
    'issuer_name': card.issuerName,
    'acquirer_name': card.issuerName,
    'amount': amount,
    'total_amount': amount,
    'currency': 376, // ILS, ISO 4217
    'is_club': false,
    'is_prepaid': false,
    'is_debit_card': card.isDebit,
  };
}

String _two(int n) => n.toString().padLeft(2, '0');

/// `yyMMddHHmmss`, as Shva's UID starts.
String _stamp(DateTime t) =>
    '${_two(t.year % 100)}${_two(t.month)}${_two(t.day)}'
    '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';

/// ISO 8601 with the local offset (`2026-12-10T14:30:00+02:00`), as the
/// backend's `approved_at` expects.
String _isoWithOffset(DateTime t) {
  final local = t.toLocal();
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final base = local.toIso8601String().split('.').first;
  return '$base$sign${_two(abs.inHours)}:${_two(abs.inMinutes % 60)}';
}
