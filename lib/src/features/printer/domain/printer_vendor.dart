import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

/// Supported receipt-printer vendors/models.
///
/// Nearly all LAN kiosk receipt printers speak **ESC/POS** over a raw TCP
/// socket (RAW/JetDirect, port 9100). What actually differs between models is
/// captured here: the [CapabilityProfile] name (code pages + quirks, resolved
/// from `esc_pos_utils_plus`' bundled `capabilities.json`), the paper width, and
/// the cut mode. A single `EscPosNetworkPrinter` transport serves every ESC/POS
/// vendor, parameterized by these fields.
///
/// Add a value here when supporting a new model, then register a factory case in
/// `ReceiptPrinterFactory`. A model that speaks a *different* protocol (e.g.
/// Star's native StarPRNT, or ZPL label printers) gets its own transport class
/// there rather than reusing the ESC/POS one.
enum PrinterVendor {
  /// Any standards-compliant ESC/POS printer over TCP:9100. Safe default.
  escPosGeneric(
    'esc_pos_generic',
    'Generic ESC/POS',
    profileName: 'default',
  ),

  /// SNBC / Beeprt BTP-S80 — 80mm ESC/POS thermal receipt printer with an
  /// auto-cutter (full cut).
  ///
  /// Its head is 640 dots (80mm at 203 DPI), but `esc_pos_utils_plus` lays
  /// content out for 576 dots — leaving ~64 dots of unused width on the right
  /// and the content clipped against the left edge. [leftMarginDots] shifts the
  /// whole receipt right by half that gap so it sits centered on the paper.
  snbcBtpS80(
    'snbc_btp_s80',
    'SNBC BTP-S80',
    profileName: 'default',
    paperWidthMm: 80,
    partialCut: false,
    leftMarginDots: 32,
  );

  const PrinterVendor(
    this.id,
    this.displayName, {
    required this.profileName,
    this.paperWidthMm = 80,
    this.partialCut = false,
    this.leftMarginDots = 0,
  });

  /// Stable identifier persisted in config.
  final String id;

  /// Human-readable label for settings UI / logs.
  final String displayName;

  /// `esc_pos_utils_plus` capability-profile name (from its bundled
  /// `capabilities.json`). `'default'` is a broadly-compatible ESC/POS profile.
  final String profileName;

  /// Receipt paper width in millimeters (58 / 72 / 80). The BTP-S80 is 80mm.
  final int paperWidthMm;

  /// Whether to use a partial (vs full) paper cut. Most receipt workflows use a
  /// full cut so the receipt separates cleanly.
  final bool partialCut;

  /// Left print margin in dots, applied once at the top of the receipt via the
  /// ESC/POS `GS L` command. Shifts the whole receipt right so content sits
  /// centered on printers whose real head is wider than the layout the ESC/POS
  /// library assumes. `0` (the default) leaves the origin at the left edge.
  final int leftMarginDots;

  /// Maps [paperWidthMm] to the library's [PaperSize]. Falls back to 80mm for
  /// any unrecognized width.
  PaperSize get paperSize {
    switch (paperWidthMm) {
      case 58:
        return PaperSize.mm58;
      case 72:
        return PaperSize.mm72;
      default:
        return PaperSize.mm80;
    }
  }

  static PrinterVendor? fromId(String? id) {
    if (id == null) return null;
    for (final v in PrinterVendor.values) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// Resolve a vendor from the backend's human label (the kiosk
  /// `printer_config.vendor` value, e.g. `"SNBC BTP-S80"`). Case-insensitive.
  /// Returns null when no vendor matches.
  static PrinterVendor? fromDisplayName(String? displayName) {
    if (displayName == null) return null;
    final needle = displayName.trim().toLowerCase();
    if (needle.isEmpty) return null;
    for (final v in PrinterVendor.values) {
      if (v.displayName.toLowerCase() == needle) return v;
    }
    return null;
  }
}
