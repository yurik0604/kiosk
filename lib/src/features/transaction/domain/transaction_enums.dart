/// Lifecycle of a kiosk purchase transaction.
///
/// Follows the offline-first / POS state-machine convention (cf. Adyen/Clover):
/// a record is written locally in [pending] the moment payment starts, advances
/// to [approved] on a successful terminal result, and to [completed] once the
/// receipt has been delivered and the record finalized. [declined]/[failed] are
/// terminal states for an unsuccessful attempt. [voided]/[refunded] are reserved
/// for post-sale reversals (not produced in Phase 1, but modeled so the schema
/// is stable when reversal flows are added).
///
/// Stored as an `int` in ObjectBox via [index]; never persist the name string so
/// reordering is a compile-time concern only if the indices are kept stable —
/// therefore APPEND new values, never reorder existing ones.
enum TxnStatus {
  pending,
  approved,
  completed,
  declined,
  failed,
  voided,
  refunded,

  /// The payment outcome couldn't be determined (or a charge couldn't be
  /// voided) — staff must check the terminal and resolve it. See
  /// `TxnRecord.statusReason`.
  reviewRequired;

  static TxnStatus fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : TxnStatus.pending;
}

/// Payment method chosen in the app (independent of the external terminal).
/// Mirrors the checkout `PaymentMethod` enum; kept as its own type so the
/// transaction module doesn't depend on the checkout feature's enum ordering.
enum TxnPaymentMethod {
  creditCard,
  giftCard,
  unknown;

  static TxnPaymentMethod fromName(String? name) {
    switch (name) {
      case 'creditCard':
        return TxnPaymentMethod.creditCard;
      case 'giftCard':
        return TxnPaymentMethod.giftCard;
      default:
        return TxnPaymentMethod.unknown;
    }
  }

  static TxnPaymentMethod fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : TxnPaymentMethod.unknown;
}

/// Where the shopper's phone number came from — recorded for auditability and
/// to reason about PII consent.
enum PhoneCaptureSource {
  /// No phone captured for this transaction.
  none,

  /// Phone came from the attached member's on-file record.
  memberOnFile,

  /// Phone was entered by the shopper during the session (e.g. for an SMS
  /// receipt).
  enteredForReceipt;

  static PhoneCaptureSource fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : PhoneCaptureSource.none;
}

/// How the receipt was delivered to the shopper.
enum TxnReceiptDelivery {
  none,
  print,
  sms;

  static TxnReceiptDelivery fromName(String? name) {
    switch (name) {
      case 'print':
        return TxnReceiptDelivery.print;
      case 'sms':
        return TxnReceiptDelivery.sms;
      default:
        return TxnReceiptDelivery.none;
    }
  }

  static TxnReceiptDelivery fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : TxnReceiptDelivery.none;
}

/// Outbox destination for a not-yet-synced transaction. Persisted by index —
/// APPEND only.
enum SyncDestination {
  /// The backend (system of record for sales); drained by `SaleSyncService`.
  beServer,

  /// LEGACY: the removed direct kiosk→ERP path. No longer written; leftover
  /// rows are retired into backend reports at startup
  /// (`SaleSyncService.parkLegacyRows`).
  erp;

  static SyncDestination fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : SyncDestination.beServer;
}

/// State of a single outbox row.
enum OutboxStatus {
  pending,
  inflight,
  synced,
  failed;

  static OutboxStatus fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : OutboxStatus.pending;
}
