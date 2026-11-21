/// Why an ERP call failed — drives the outbox retry policy.
enum ErpFailureKind {
  /// Network / timeout / 5xx / unparsable response. Retry with backoff.
  transient,

  /// Credentials or permissions rejected (e.g. OTECH "Login to POS Failed").
  /// Not the sale's fault: retried on a long backoff so the queue drains by
  /// itself once the kiosk's `erp_config` is fixed.
  config,

  /// The ERP rejected the sale's content (unknown item/color/size code, missing
  /// or over-long field, bad totals). Retrying the same payload cannot succeed;
  /// the row is parked as failed for staff.
  data,

  /// The ERP already holds a sale with this reference (idempotent replay after
  /// an unknown outcome). Resolved by looking the existing document up.
  duplicate,
}

/// A classified ERP failure.
class ErpException implements Exception {
  const ErpException(this.kind, this.message);

  final ErpFailureKind kind;
  final String message;

  bool get isRetryable =>
      kind == ErpFailureKind.transient || kind == ErpFailureKind.config;

  @override
  String toString() => 'ErpException(${kind.name}): $message';
}
