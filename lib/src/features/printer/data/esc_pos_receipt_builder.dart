import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/intl.dart';

import '../domain/printer_vendor.dart';
import '../domain/receipt_document.dart';

/// Turns a [ReceiptDocument] into an ESC/POS byte stream for a given
/// [PrinterVendor].
///
/// The vendor supplies the [PaperSize] and cut mode; the [CapabilityProfile]
/// (loaded once, async) carries the printer's code pages so text and the cut
/// command are emitted with the bytes that model understands. All ESC/POS
/// receipt printers accept this stream — the builder is transport-agnostic (the
/// bytes are handed to whatever transport, TCP today).
///
/// Note on non-Latin text (Hebrew/Arabic/Cyrillic): the `Generator` encodes
/// text with `latin1` by default, which can't represent characters outside
/// U+0000–U+00FF (including the `₪` sign) and *throws* if given one — which
/// would abort a live print. To keep printing robust, every string is passed
/// through [_safe], which substitutes `?` for unrepresentable characters, and
/// amounts use the ISO currency code (`ILS`) rather than the `₪` glyph. True
/// Hebrew/Arabic rendering would require selecting a matching printer code page
/// — the seam for that is the profile choice on [PrinterVendor], isolated here.
class EscPosReceiptBuilder {
  EscPosReceiptBuilder(this.vendor, this._profile);

  final PrinterVendor vendor;
  final CapabilityProfile _profile;

  /// Loads the vendor's capability profile, then returns a ready builder.
  static Future<EscPosReceiptBuilder> forVendor(PrinterVendor vendor) async {
    final profile = await CapabilityProfile.load(name: vendor.profileName);
    return EscPosReceiptBuilder(vendor, profile);
  }

  List<int> build(ReceiptDocument doc) {
    final g = Generator(vendor.paperSize, _profile);
    final bytes = <int>[];

    bytes.addAll(g.reset());

    // ---- Header ---------------------------------------------------------
    if (doc.storeName.isNotEmpty) {
      bytes.addAll(g.text(
        _safe(doc.storeName),
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size2,
        ),
      ));
    }
    if (doc.storeLocation.isNotEmpty) {
      bytes.addAll(g.text(
        _safe(doc.storeLocation),
        styles: const PosStyles(align: PosAlign.center),
      ));
    }

    if (doc.isExchangeSlip) {
      bytes.addAll(g.text(
        'EXCHANGE SLIP',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ));
    }

    final dateStr = DateFormat('yyyy-MM-dd  HH:mm').format(doc.timestamp);
    bytes.addAll(g.text(dateStr, styles: const PosStyles(align: PosAlign.center)));
    bytes.addAll(g.hr());

    // ---- Line items -----------------------------------------------------
    for (final line in doc.lines) {
      if (doc.isExchangeSlip) {
        // Price-less gift receipt: name (+ variant) only.
        bytes.addAll(
            g.text(_safe(line.name), styles: const PosStyles(bold: true)));
        if (line.variant.isNotEmpty) {
          bytes.addAll(g.text('  ${_safe(line.variant)}'));
        }
      } else {
        // Name on the left (9/12), price right-aligned (3/12).
        bytes.addAll(g.row([
          PosColumn(text: _safe(line.name), width: 9),
          PosColumn(
            text: _safe(doc.formatAmount(line.price)),
            width: 3,
            styles: const PosStyles(align: PosAlign.right),
          ),
        ]));
        if (line.variant.isNotEmpty) {
          bytes.addAll(g.text(
            '  ${_safe(line.variant)}',
            styles: const PosStyles(fontType: PosFontType.fontB),
          ));
        }
      }
    }

    // ---- Totals (suppressed on exchange slips) --------------------------
    if (!doc.isExchangeSlip) {
      bytes.addAll(g.hr());
      if (doc.hasMemberDiscount) {
        bytes.addAll(_amountRow(
          g,
          'Subtotal',
          _safe(doc.formatAmount(doc.subtotal)),
        ));
        bytes.addAll(_amountRow(
          g,
          'Member discount',
          // Negated so the amount prints as a deduction, e.g. -₪24.89.
          _safe(doc.formatAmount(-doc.memberDiscount)),
        ));
      }
      bytes.addAll(_amountRow(
        g,
        'TOTAL',
        _safe(doc.formatAmount(doc.total)),
        bold: true,
        large: true,
      ));
      bytes.addAll(g.hr());
    }

    // ---- Footer ---------------------------------------------------------
    if (doc.transactionId != null && doc.transactionId!.isNotEmpty) {
      bytes.addAll(g.text(
        'Ref: ${_safe(doc.transactionId!)}',
        styles: const PosStyles(align: PosAlign.center),
      ));
    }
    bytes.addAll(g.text(
      doc.isExchangeSlip ? 'Present this slip for exchanges' : 'Thank you!',
      styles: const PosStyles(align: PosAlign.center, bold: true),
    ));

    bytes.addAll(g.feed(2));
    bytes.addAll(g.cut(
      mode: vendor.partialCut ? PosCutMode.partial : PosCutMode.full,
    ));

    return bytes;
  }

  /// A label-left / amount-right row for the totals block.
  List<int> _amountRow(
    Generator g,
    String label,
    String amount, {
    bool bold = false,
    bool large = false,
  }) {
    final labelStyle = PosStyles(
      bold: bold,
      height: large ? PosTextSize.size2 : PosTextSize.size1,
      width: large ? PosTextSize.size2 : PosTextSize.size1,
    );
    final amountStyle = PosStyles(
      align: PosAlign.right,
      bold: bold,
      height: large ? PosTextSize.size2 : PosTextSize.size1,
      width: large ? PosTextSize.size2 : PosTextSize.size1,
    );
    return g.row([
      PosColumn(text: label, width: 7, styles: labelStyle),
      PosColumn(text: amount, width: 5, styles: amountStyle),
    ]);
  }

  /// Replaces any character the printer's default (latin1/CP437) code page can't
  /// encode with `?`, so a stray Unicode character in a product name never
  /// aborts the whole print job. The `Generator` encodes with `latin1` by
  /// default; anything outside U+0000–U+00FF is not representable there.
  ///
  /// This is the pragmatic safety net; true Hebrew/Arabic glyph rendering would
  /// require selecting a matching printer code page (the profile seam noted in
  /// the class doc).
  static String _safe(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      sb.writeCharCode(rune <= 0xFF ? rune : 0x3F /* '?' */);
    }
    return sb.toString();
  }
}
