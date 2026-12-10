import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

import '../domain/printer_vendor.dart';
import '../domain/receipt_document.dart';
import '../domain/receipt_layout.dart';
import 'receipt_rasterizer.dart';

/// Turns a [ReceiptDocument] into an ESC/POS byte stream for a given
/// [PrinterVendor].
///
/// The document is first laid out in its language ([buildReceiptLayout] —
/// the same rows the on-screen preview draws), then printed one of two ways:
///
/// * **Text** (English): the printer's own fonts, via the `Generator`. The
///   vendor supplies the [PaperSize] and cut mode; the [CapabilityProfile]
///   (loaded once, async) carries the printer's code pages. The `Generator`
///   encodes text as latin1 and *throws* on anything outside U+0000–U+00FF,
///   which would abort a live print — so every string passes through [_safe]
///   (`?` for the unrepresentable) and amounts use the ISO code (`ILS`) rather
///   than `₪`.
/// * **Image** (Hebrew — [ReceiptLanguage.printsAsImage]): drawn by
///   [ReceiptRasterizer] with Flutter's text engine (Hebrew glyphs,
///   right-to-left layout, `₪`) and sent as a raster image with the vendor's
///   [PrinterVendor.imageCommand].
class EscPosReceiptBuilder {
  EscPosReceiptBuilder(this.vendor, this._profile);

  final PrinterVendor vendor;
  final CapabilityProfile _profile;

  /// Loads the vendor's capability profile, then returns a ready builder.
  static Future<EscPosReceiptBuilder> forVendor(PrinterVendor vendor) async {
    final profile = await CapabilityProfile.load(name: vendor.profileName);
    return EscPosReceiptBuilder(vendor, profile);
  }

  Future<List<int>> build(ReceiptDocument doc) async {
    final g = Generator(vendor.paperSize, _profile);
    final rows = buildReceiptLayout(doc);
    final bytes = <int>[...g.reset()];

    // Shift the whole receipt right by the vendor's left margin so content sits
    // centered on printers whose head is wider than the library's layout (e.g.
    // the BTP-S80's 640-dot head vs the assumed 576). `GS L nL nH` sets the
    // left margin in dots; skipped when zero so generic printers are untouched.
    if (vendor.leftMarginDots > 0) {
      final m = vendor.leftMarginDots;
      bytes.addAll([0x1D, 0x4C, m & 0xFF, (m >> 8) & 0xFF]);
    }

    if (doc.language.printsAsImage) {
      final bitmap = await ReceiptRasterizer(
        widthDots: vendor.paperSize.width,
        direction: doc.language.direction,
      ).render(rows);
      bytes.addAll(escPosImage(bitmap, vendor.imageCommand));
    } else {
      for (final row in rows) {
        bytes.addAll(_textRow(g, row));
      }
    }

    bytes
      ..addAll(g.feed(2))
      ..addAll(
        g.cut(mode: vendor.partialCut ? PosCutMode.partial : PosCutMode.full),
      );
    return bytes;
  }

  /// One layout row in the printer's text mode.
  ///
  /// Every style pins its `fontType`: the generator only emits a font command
  /// when it's non-null, so a row after a small (Font B) line would otherwise
  /// stay small.
  List<int> _textRow(Generator g, ReceiptRow row) => switch (row) {
    ReceiptRuleRow() => g.hr(),
    ReceiptTextRow(:final text, :final indent) => g.text(
      _safe(indent ? '  $text' : text),
      styles: _styles(
        row.size,
        bold: row.bold,
        align: row.centered ? PosAlign.center : PosAlign.left,
      ),
    ),
    ReceiptPairRow() => _pairRow(g, row),
  };

  /// A label-left / value-right row. Column widths (of 12) by kind: an item
  /// name takes 9; a totals label 7 — 6 for the double-width TOTAL, whose
  /// amount would otherwise wrap its last digit; a payment detail's label 5,
  /// leaving room for a 23-digit Shva UID.
  List<int> _pairRow(Generator g, ReceiptPairRow row) {
    final startWidth = switch (row.kind) {
      ReceiptPairKind.item => 9,
      ReceiptPairKind.amount => row.size == ReceiptTextSize.large ? 6 : 7,
      ReceiptPairKind.detail => 5,
    };
    final indent = row.kind == ReceiptPairKind.detail ? '  ' : '';
    return g.row([
      PosColumn(
        text: _safe('$indent${row.start}'),
        width: startWidth,
        styles: _styles(row.size, bold: row.bold),
      ),
      PosColumn(
        text: _safe(row.end),
        width: 12 - startWidth,
        styles: _styles(row.size, bold: row.bold, align: PosAlign.right),
      ),
    ]);
  }

  static PosStyles _styles(
    ReceiptTextSize size, {
    bool bold = false,
    PosAlign align = PosAlign.left,
  }) {
    final large = size == ReceiptTextSize.large;
    return PosStyles(
      align: align,
      bold: bold,
      height: large ? PosTextSize.size2 : PosTextSize.size1,
      width: large ? PosTextSize.size2 : PosTextSize.size1,
      fontType: size == ReceiptTextSize.small
          ? PosFontType.fontB
          : PosFontType.fontA,
    );
  }

  /// Replaces any character the printer's default (latin1/CP437) code page
  /// can't encode with `?`, so a stray Unicode character in a product name
  /// never aborts the whole print job.
  static String _safe(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      sb.writeCharCode(rune <= 0xFF ? rune : 0x3F /* '?' */);
    }
    return sb.toString();
  }
}
