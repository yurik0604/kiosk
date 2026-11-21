/// Where a transaction stands with the ERP. Persisted on `TxnRecord` as an int
/// via [index] — APPEND new values, never reorder.
enum ErpSyncStatus {
  /// The kiosk has no ERP integration, or the sale was never paid.
  notRequired,

  /// Paid; queued for (or currently being) posted to the ERP.
  pending,

  /// The ERP accepted the sale; `TxnRecord.invoiceNumber` holds its document no.
  posted,

  /// The ERP rejected the sale's content — needs staff attention (admin retry).
  failed;

  static ErpSyncStatus fromIndex(int i) =>
      (i >= 0 && i < values.length) ? values[i] : ErpSyncStatus.notRequired;
}
