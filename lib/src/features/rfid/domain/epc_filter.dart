/// A reader-side EPC inventory filter (LLRP `C1G2Filter`): the reader keeps
/// only tags whose EPC memory matches [pattern] at [bitOffset], dropping all
/// others *before* they are reported — cheaper than filtering in the app.
///
/// This is a coarse, air-protocol bit match on the RAW EPC. It is complementary
/// to the app-side prefix/barcode filter (`group_filter_step`), which decodes
/// the EPC and matches GS1 company prefixes precisely. Use the reader filter to
/// shed obvious non-matching noise; keep the app filter for exact merchandise
/// identification.
///
/// ## Config string format (the backend `rfid_config.mask`)
///
/// - `""` (empty) → no filter.
/// - `"0x<hex>"` → match [hex] at the default offset (start of EPC data).
/// - `"<bitOffset>:0x<hex>"` → match [hex] starting at [bitOffset] bits into the
///   EPC memory bank.
///
/// The `0x` prefix is the expected syntax (it is how filters are conventionally
/// written) but optional — a bare `"<hex>"` is also accepted. [hex] is matched
/// nibble-aligned; its length in bits = `hex.length * 4`.
///
/// Examples:
/// - `"0x30"` → keep only EPCs whose first byte is `0x30` (SGTIN-96 header).
/// - `"48:0x0614141"` → match the GS1 company prefix bits at offset 48.
class EpcFilter {
  const EpcFilter({required this.bitOffset, required this.pattern});

  /// Bit offset into the EPC memory bank where matching begins. The first 32
  /// bits of the EPC bank are the CRC (16) + PC (16) words; EPC data starts at
  /// bit 32, which is the sensible default when a bare hex pattern is given.
  final int bitOffset;

  /// Hex pattern (no `0x`), e.g. `"30"`. Matched bit length is
  /// `pattern.length * 4`.
  final String pattern;

  /// Bit length of the pattern (4 bits per hex nibble).
  int get bitLength => pattern.length * 4;

  static const int defaultBitOffset = 32;

  /// Parse the backend `mask` string. Returns null for empty/invalid input
  /// (⇒ no reader-side filter; the app-side filter still applies).
  static EpcFilter? tryParse(String? raw) {
    final s = raw?.trim();
    if (s == null || s.isEmpty) return null;

    String hex;
    int offset;
    final colon = s.indexOf(':');
    if (colon >= 0) {
      final off = int.tryParse(s.substring(0, colon).trim());
      if (off == null || off < 0) return null;
      offset = off;
      hex = s.substring(colon + 1).trim();
    } else {
      offset = defaultBitOffset;
      hex = s;
    }
    // Strip an optional 0x prefix and validate the hex.
    if (hex.toLowerCase().startsWith('0x')) hex = hex.substring(2);
    if (hex.isEmpty || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) return null;
    return EpcFilter(bitOffset: offset, pattern: hex.toUpperCase());
  }

  /// Native channel shape (camelCase), matching the Kotlin parser keys.
  Map<String, dynamic> toChannelMap() => {
        'bitOffset': bitOffset,
        'pattern': pattern,
      };

  @override
  bool operator ==(Object other) =>
      other is EpcFilter &&
      other.bitOffset == bitOffset &&
      other.pattern == pattern;

  @override
  int get hashCode => Object.hash(bitOffset, pattern);

  @override
  String toString() => 'EpcFilter($bitOffset:$pattern)';
}
