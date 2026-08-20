/// Outcome of a single tag deactivation/write, keyed by the tag's EPC.
///
/// Returned (as a list) from a post-payment deactivation pass so the UI can show
/// which tags were deactivated and which still need attention. [ok] is the only
/// success state; everything else carries a [code]/[message] for diagnostics.
class TagWriteResult {
  const TagWriteResult({
    required this.epc,
    required this.ok,
    this.code,
    this.message,
  });

  /// EPC that was targeted (the value at scan time). For a successful [maskEpc]
  /// write the tag's on-air EPC will have changed after this returns.
  final String epc;

  /// True when the tag was successfully deactivated.
  final bool ok;

  /// Native/LLRP result code when known. For `C1G2Write`: 0 = success,
  /// 1 = memory overrun, 2 = memory locked, 3 = insufficient power, etc.
  /// Negative/custom codes are used for app-level failures (e.g. -1 = timeout /
  /// tag never seen).
  final int? code;

  /// Human-readable failure reason (null on success).
  final String? message;

  factory TagWriteResult.fromMap(Map<dynamic, dynamic> map) => TagWriteResult(
        epc: (map['epc'] as String? ?? '').toUpperCase(),
        ok: map['ok'] as bool? ?? false,
        code: (map['code'] as num?)?.toInt(),
        message: map['message'] as String?,
      );

  @override
  String toString() =>
      'TagWriteResult($epc, ok=$ok, code=$code${message != null ? ", $message" : ""})';
}
