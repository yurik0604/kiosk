import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// How a card charge is split (Israeli credit terms).
enum PaymentPlanKind {
  /// One payment (Shva "regular" credit).
  single,

  /// Interest-free payments: the store splits the amount at the sale
  /// ("תשלומים"). The first payment absorbs the agorot that don't divide.
  installments,

  /// Credit payments: the card company splits the amount after the sale and
  /// charges the cardholder its interest ("קרדיט").
  credit,
}

/// The split the shopper chose for a card charge: [payments] in total, under
/// [kind]. Vendor-neutral — each terminal adapter maps it to its own request.
@immutable
class PaymentPlan {
  const PaymentPlan._(this.kind, this.payments);

  /// One payment: what every charge was before splitting existed.
  static const PaymentPlan single = PaymentPlan._(PaymentPlanKind.single, 1);

  /// [payments] interest-free payments (at least 2).
  factory PaymentPlan.installments(int payments) {
    RangeError.checkValueInInterval(payments, 2, maxPayments, 'payments');
    return PaymentPlan._(PaymentPlanKind.installments, payments);
  }

  /// [payments] credit payments the card company splits (at least 2).
  factory PaymentPlan.credit(int payments) {
    RangeError.checkValueInInterval(payments, 2, maxPayments, 'payments');
    return PaymentPlan._(PaymentPlanKind.credit, payments);
  }

  /// The most payments any card allows (the backend's `MAX_INSTALLMENTS`).
  static const int maxPayments = 36;

  final PaymentPlanKind kind;

  /// Number of payments in total, the first included.
  final int payments;

  bool get isSplit => payments > 1;

  /// How [amount] is divided into interest-free payments, in agorot as the
  /// terminal divides it: equal payments, the remainder added to the first.
  /// For a [single] plan, `first` is the whole amount and `other` 0. Not
  /// meaningful for [PaymentPlanKind.credit], whose split (with interest) is
  /// the card company's.
  ({int first, int other}) splitMinor(int amountMinor) {
    if (payments <= 1) return (first: amountMinor, other: 0);
    final other = amountMinor ~/ payments;
    return (first: amountMinor - other * (payments - 1), other: other);
  }

  @override
  bool operator ==(Object other) =>
      other is PaymentPlan && other.kind == kind && other.payments == payments;

  @override
  int get hashCode => Object.hash(kind, payments);

  @override
  String toString() => 'PaymentPlan(${kind.name} × $payments)';
}

/// The store's rules for splitting a card payment, as the dashboard sets them
/// (`effective_payment_config.installments`: the group's, or the kiosk's own):
/// up to [maxFreePayments] payments are interest-free, more — up to
/// [maxPayments] — are credit payments; no payment may come to less than
/// [minPayment] (₪). On top of that, the card companies' own rules for credit
/// payments ([creditMinPayments], [creditMinPaymentMinor]) are applied, so the
/// kiosk never offers a split that every card would refuse.
@immutable
class InstallmentPolicy {
  const InstallmentPolicy({
    this.maxFreePayments = 1,
    this.maxPayments = 1,
    this.minPayment = 0,
  });

  /// No splitting: one payment, as before the setting existed.
  static const InstallmentPolicy off = InstallmentPolicy();

  /// The fewest payments a credit ("קרדיט") deal may have (card companies'
  /// rule; Shva declines fewer with "installments below limit").
  static const int creditMinPayments = 3;

  /// The least a credit payment may come to, in agorot (₪25 — the common
  /// card-company minimum; a card with a higher one is declined by its issuer).
  static const int creditMinPaymentMinor = 2500;

  /// Most payments that are interest-free (1: none).
  final int maxFreePayments;

  /// Most payments in total (1: splitting off).
  final int maxPayments;

  /// The least (₪) any one payment may come to; 0: no minimum. It caps the
  /// number of payments by the total: with ₪50, a ₪100 sale splits in 2 at
  /// most.
  final double minPayment;

  /// Tolerant of a missing or malformed value: anything unusable is [off], and
  /// the counts are clamped to what a card can take.
  factory InstallmentPolicy.fromJson(Object? json) {
    if (json is! Map) return off;
    int count(Object? value) =>
        value is num ? value.toInt().clamp(1, PaymentPlan.maxPayments) : 1;
    final max = count(json['max_payments']);
    final free = count(json['max_free_payments']).clamp(1, max);
    final minPayment = json['min_payment'];
    return InstallmentPolicy(
      maxFreePayments: free,
      maxPayments: max,
      minPayment: minPayment is num && minPayment > 0
          ? minPayment.toDouble()
          : 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'max_free_payments': maxFreePayments,
    'max_payments': maxPayments,
    'min_payment': minPayment,
  };

  bool get isOff => maxPayments <= 1;

  /// Whether a sale of [total] may be split (else it is one payment, without
  /// asking the shopper).
  bool offersFor(double total) => plansFor(total).length > 1;

  /// The choices for a sale of [total], one payment first; just [single] when
  /// no split is possible for it. A split is offered only when its smallest
  /// payment (the terminal puts the odd agorot on the first) reaches
  /// [minPayment] — and, for credit, the card companies' minimums.
  List<PaymentPlan> plansFor(double total) {
    final totalMinor = (total * 100).round();
    if (isOff || totalMinor <= 0) return const [PaymentPlan.single];
    // At least one agora per payment, whatever the setting.
    final minMinor = math.max(1, (minPayment * 100).round());
    return [
      PaymentPlan.single,
      for (var n = 2; n <= maxPayments; n++)
        if (totalMinor ~/ n >= minMinor)
          if (n <= maxFreePayments)
            PaymentPlan.installments(n)
          else if (n >= creditMinPayments &&
              totalMinor ~/ n >= creditMinPaymentMinor)
            PaymentPlan.credit(n),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is InstallmentPolicy &&
      other.maxFreePayments == maxFreePayments &&
      other.maxPayments == maxPayments &&
      other.minPayment == minPayment;

  @override
  int get hashCode => Object.hash(maxFreePayments, maxPayments, minPayment);

  @override
  String toString() =>
      'InstallmentPolicy(free ≤ $maxFreePayments, max $maxPayments, '
      '≥ ₪$minPayment each)';
}
