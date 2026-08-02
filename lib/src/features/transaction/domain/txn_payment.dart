import 'package:objectbox/objectbox.dart';

import 'transaction_enums.dart';
import 'txn_record.dart';

/// A single tender against a [TxnRecord] — the result of one charge on the
/// external payment terminal.
///
/// The kiosk is a merchant using an external terminal SDK: it never sees raw
/// card data (PAN/CVV/track/PIN), so none of those are — or can be — modeled
/// here. We keep only the fields the app itself owns ([method], [amount],
/// [approved]) plus [terminalResponseJson], the terminal SDK's full response
/// stored VERBATIM. Any vendor-specific reference (auth code, masked card,
/// terminal txn id, EMV AID, …) lives inside that JSON, so nothing the terminal
/// returns is ever lost and no schema change is needed when the real SDK lands.
///
/// [approved] and [amount] are promoted out of the JSON (they are the app's own
/// values, not card data) because they drive the balance-equation check,
/// split-payment allocation, and admin search without parsing every row.
@Entity()
class TxnPayment {
  @Id()
  int id;

  /// Backing int for [method].
  int methodIndex;

  double amount;
  String currencyCode;

  bool approved;
  String? resultReason;

  /// Order within a split payment (0-based).
  int paymentSequence;

  /// The external terminal SDK's entire response, stored verbatim. Generic for
  /// now (no terminal chosen); refined into typed fields only if/when a specific
  /// value needs indexing.
  String terminalResponseJson;

  @Property(type: PropertyType.date)
  DateTime createdAt;

  final record = ToOne<TxnRecord>();

  TxnPayment({
    this.id = 0,
    this.methodIndex = 0,
    this.amount = 0,
    this.currencyCode = '',
    this.approved = false,
    this.resultReason,
    this.paymentSequence = 0,
    this.terminalResponseJson = '{}',
    required this.createdAt,
  });

  @Transient()
  TxnPaymentMethod get method => TxnPaymentMethod.fromIndex(methodIndex);
  set method(TxnPaymentMethod v) => methodIndex = v.index;
}
