/// How a paid tag is "deactivated" at checkout.
///
/// Retail best practice (and this app's flow) is to deactivate ONLY on payment
/// confirmation, never on scan — so an unpaid basket still alarms at the exit.
/// The concrete mechanism varies by hardware/tag, so this is an open enum:
/// only [maskEpc] is implemented today; the others are declared so config and
/// UI can already carry them and the native layer can add them incrementally.
enum DeactivationMethod {
  /// No post-payment tag action. The deactivation pipeline step is skipped.
  none,

  /// Overwrite one EPC-bank word (default word 2, the SGTIN header) with a fixed
  /// "sold" marker (e.g. `0x1111`). Invalidates the GS1 identity so the tag no
  /// longer reads as a live product. Implemented via LLRP `C1G2Write`.
  maskEpc,

  /// Flip the Gen2/UCODE EAS ("alarm") flag off, leaving the EPC intact — the
  /// AdvanPay-style approach. NOT yet implemented on the native side.
  easBit,

  /// Permanently kill the tag (Gen2 `Kill`), preventing any future read. NOT yet
  /// implemented; destructive and irreversible — keep behind explicit config.
  kill;

  static DeactivationMethod fromId(String? id) {
    switch (id) {
      case 'maskEpc':
      case 'mask':
        return DeactivationMethod.maskEpc;
      case 'easBit':
      case 'eas':
        return DeactivationMethod.easBit;
      case 'kill':
        return DeactivationMethod.kill;
      case 'none':
      case null:
      case '':
        return DeactivationMethod.none;
      default:
        return DeactivationMethod.none;
    }
  }

  String get id {
    switch (this) {
      case DeactivationMethod.none:
        return 'none';
      case DeactivationMethod.maskEpc:
        return 'maskEpc';
      case DeactivationMethod.easBit:
        return 'easBit';
      case DeactivationMethod.kill:
        return 'kill';
    }
  }
}

/// Post-payment tag-deactivation settings, parsed from the nested
/// `rfid_config.deactivation` object.
///
/// ```json
/// "deactivation": {
///   "method": "maskEpc",
///   "mask_word": "1111",
///   "word_pointer": 2
/// }
/// ```
///
/// [isActive] gates the whole pipeline step: when the method is [DeactivationMethod.none]
/// (or the method's required params are missing) the checkout flow skips
/// deactivation entirely.
class DeactivationConfig {
  const DeactivationConfig({
    this.method = DeactivationMethod.none,
    this.maskWord = '',
    this.wordPointer = 2,
  });

  static const disabled = DeactivationConfig();

  /// Which mechanism to use. [DeactivationMethod.none] disables the step.
  final DeactivationMethod method;

  /// The 16-bit word (4 hex chars, e.g. `"1111"`) written into the EPC bank for
  /// [DeactivationMethod.maskEpc]. Ignored by other methods.
  final String maskWord;

  /// EPC-bank word offset to write for [DeactivationMethod.maskEpc]. Word 2 is
  /// the first EPC content word (the SGTIN header); words 0–1 are CRC + PC.
  final int wordPointer;

  /// True when a deactivation should actually run for this config. For
  /// [DeactivationMethod.maskEpc] a valid 4-hex-char [maskWord] is required.
  bool get isActive {
    switch (method) {
      case DeactivationMethod.none:
        return false;
      case DeactivationMethod.maskEpc:
        return _isValidHexWord(maskWord);
      case DeactivationMethod.easBit:
      case DeactivationMethod.kill:
        // Declared but not implemented natively yet — treated as inactive so the
        // flow doesn't attempt an unsupported op. Flip on when native support lands.
        return false;
    }
  }

  /// The EPC a tag reports after a successful [DeactivationMethod.maskEpc]
  /// write: [maskWord] replaces EPC-bank word [wordPointer] (word 2 is the first
  /// EPC word). Returns [epc] unchanged when no mask is written, or when that
  /// word lies outside the EPC.
  String maskedEpc(String epc) {
    if (method != DeactivationMethod.maskEpc || !isActive) return epc;
    final start = (wordPointer - 2) * 4;
    if (start < 0 || start + 4 > epc.length) return epc;
    return (epc.substring(0, start) + maskWord + epc.substring(start + 4))
        .toUpperCase();
  }

  /// A single hex word: exactly 4 hex digits (16 bits).
  static bool _isValidHexWord(String s) =>
      RegExp(r'^[0-9a-fA-F]{4}$').hasMatch(s);

  factory DeactivationConfig.fromJson(Map<String, dynamic> json) {
    return DeactivationConfig(
      method: DeactivationMethod.fromId(json['method'] as String?),
      maskWord: (json['mask_word'] as String? ?? '').trim(),
      wordPointer: (json['word_pointer'] as num?)?.toInt() ?? 2,
    );
  }

  Map<String, dynamic> toJson() => {
        'method': method.id,
        'mask_word': maskWord,
        'word_pointer': wordPointer,
      };

  /// Native-channel payload. Sent inside the connect config so the driver knows
  /// how to deactivate without another round-trip.
  Map<String, dynamic> toChannelMap() => {
        'method': method.id,
        'maskWord': maskWord,
        'wordPointer': wordPointer,
      };

  @override
  bool operator ==(Object other) =>
      other is DeactivationConfig &&
      other.method == method &&
      other.maskWord == maskWord &&
      other.wordPointer == wordPointer;

  @override
  int get hashCode => Object.hash(method, maskWord, wordPointer);
}
