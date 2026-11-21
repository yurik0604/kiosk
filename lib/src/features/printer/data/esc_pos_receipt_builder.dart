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

    // Shift the whole receipt right by the vendor's left margin so content sits
    // centered on printers whose head is wider than the library's layout (e.g.
    // the BTP-S80's 640-dot head vs the assumed 576). `GS L nL nH` sets the
    // left margin in dots; skipped when zero so generic printers are untouched.
    if (vendor.leftMarginDots > 0) {
      final m = vendor.leftMarginDots;
      bytes.addAll([0x1D, 0x4C, m & 0xFF, (m >> 8) & 0xFF]);
    }

    // ---- Header ---------------------------------------------------------
    if (doc.storeName.isNotEmpty) {
      bytes.addAll(
        g.text(
          _safe(doc.storeName),
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            height: PosTextSize.size2,
            width: PosTextSize.size2,
          ),
        ),
      );
    }
    if (doc.storeLocation.isNotEmpty) {
      bytes.addAll(
        g.text(
          _safe(doc.storeLocation),
          styles: const PosStyles(align: PosAlign.center),
        ),
      );
    }

    if (doc.isExchangeSlip) {
      bytes.addAll(
        g.text(
          'EXCHANGE SLIP',
          styles: const PosStyles(align: PosAlign.center, bold: true),
        ),
      );
    }

    final dateStr = DateFormat('yyyy-MM-dd  HH:mm').format(doc.timestamp);
    bytes.addAll(
      g.text(dateStr, styles: const PosStyles(align: PosAlign.center)),
    );
    final invoice = doc.invoiceNumber;
    if (invoice != null && invoice.isNotEmpty && !doc.isExchangeSlip) {
      bytes.addAll(
        g.text(
          'Invoice/Receipt: ${_safe(invoice)}',
          styles: const PosStyles(align: PosAlign.center, bold: true),
        ),
      );
    }
    final receiptNo = doc.receiptNumber;
    if (receiptNo != null && receiptNo.isNotEmpty) {
      bytes.addAll(
        g.text(
          'Receipt no: ${_safe(receiptNo)}',
          styles: const PosStyles(align: PosAlign.center),
        ),
      );
    }
    bytes.addAll(g.hr());

    // ---- Line items -----------------------------------------------------
    for (final line in doc.lines) {
      if (doc.isExchangeSlip) {
        // Price-less gift receipt: name, then the barcode + variant sub-line.
        bytes.addAll(
          g.text(_safe(line.name), styles: const PosStyles(bold: true)),
        );
        final sub = _barcodeVariantLine(line);
        if (sub.isNotEmpty) {
          bytes.addAll(g.text(sub));
        }
      } else {
        // Name on the left (9/12), price right-aligned (3/12). Both columns
        // pin Font A so every item name prints at full size like the first:
        // the previous line's variant switches the printer to the smaller
        // Font B, and the generator only emits a font command when a style's
        // `fontType` is non-null — a null here would leave the row in Font B.
        bytes.addAll(
          g.row([
            PosColumn(
              text: _safe(line.name),
              width: 9,
              styles: const PosStyles(fontType: PosFontType.fontA),
            ),
            PosColumn(
              text: _safe(doc.formatAmount(line.price)),
              width: 3,
              styles: const PosStyles(
                align: PosAlign.right,
                fontType: PosFontType.fontA,
              ),
            ),
          ]),
        );
        // Directly under the name: barcode digits, then the size/color, on the
        // same sub-line in the small font.
        final sub = _barcodeVariantLine(line);
        if (sub.isNotEmpty) {
          bytes.addAll(
            g.text(sub, styles: const PosStyles(fontType: PosFontType.fontB)),
          );
        }
      }
    }

    // ---- Totals (suppressed on exchange slips) --------------------------
    if (!doc.isExchangeSlip) {
      bytes.addAll(g.hr());
      if (doc.hasMemberDiscount) {
        bytes.addAll(
          _amountRow(g, 'Subtotal', _safe(doc.formatAmount(doc.subtotal))),
        );
        bytes.addAll(
          _amountRow(
            g,
            'Member discount',
            // Negated so the amount prints as a deduction, e.g. -₪24.89.
            _safe(doc.formatAmount(-doc.memberDiscount)),
          ),
        );
      }
      bytes.addAll(
        _amountRow(
          g,
          'TOTAL',
          _safe(doc.formatAmount(doc.total)),
          bold: true,
          large: true,
        ),
      );
      bytes.addAll(g.hr());
    }

    // ---- Footer ---------------------------------------------------------
    if (doc.transactionId != null && doc.transactionId!.isNotEmpty) {
      bytes.addAll(
        g.text(
          'Ref: ${_safe(doc.transactionId!)}',
          styles: const PosStyles(align: PosAlign.center),
        ),
      );
    }
    bytes.addAll(
      g.text(
        doc.isExchangeSlip ? 'Present this slip for exchanges' : 'Thank you!',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );

    bytes.addAll(g.feed(2));
    bytes.addAll(
      g.cut(mode: vendor.partialCut ? PosCutMode.partial : PosCutMode.full),
    );

    return bytes;
  }

  /// The indented sub-line printed under an item name: the barcode digits first,
  /// then the size/color variant after a gap. Either part may be absent; returns
  /// an empty string when the line has neither, so the caller can skip it.
  String _barcodeVariantLine(ReceiptLine line) {
    final parts = <String>[
      if (line.barcode.isNotEmpty) _safe(line.barcode),
      if (line.variant.isNotEmpty) _safe(line.variant),
    ];
    if (parts.isEmpty) return '';
    return '  ${parts.join('   ')}';
  }

  /// A label-left / amount-right row for the totals block.
  ///
  /// `fontType: fontA` is pinned on both columns so these rows print at full
  /// size like the items — the last item's variant leaves the printer in the
  /// smaller Font B, and a null fontType would carry that over.
  ///
  /// The [large] (TOTAL) row prints double-width; a double-width amount is too
  /// wide for the default 5/12 amount column and the library would wrap its
  /// last digit onto a new line. Widening the amount column to 6/12 for the
  /// large case gives it room to stay on one line, big and bold.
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
      fontType: PosFontType.fontA,
    );
    final amountStyle = PosStyles(
      align: PosAlign.right,
      bold: bold,
      height: large ? PosTextSize.size2 : PosTextSize.size1,
      width: large ? PosTextSize.size2 : PosTextSize.size1,
      fontType: PosFontType.fontA,
    );
    final labelWidth = large ? 6 : 7;
    final amountWidth = large ? 6 : 5;
    return g.row([
      PosColumn(text: label, width: labelWidth, styles: labelStyle),
      PosColumn(text: amount, width: amountWidth, styles: amountStyle),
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
