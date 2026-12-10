import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/receipt_document.dart';
import '../domain/receipt_language.dart';
import '../domain/receipt_layout.dart';

/// A paper-like on-screen preview of a [ReceiptDocument]. It draws the same
/// layout rows the printer prints ([buildReceiptLayout]), in the receipt's
/// language and direction: monospace like the printer's own font for English,
/// the device font for Hebrew (printed as an image drawn the same way).
/// Purely presentational.
class ReceiptPreview extends StatelessWidget {
  const ReceiptPreview({super.key, required this.document});

  final ReceiptDocument document;

  static const TextStyle _mono = TextStyle(
    fontFamily: 'monospace',
    fontFamilyFallback: ['Courier', 'RobotoMono'],
    fontSize: 13,
    height: 1.35,
    color: Colors.black87,
  );

  static const TextStyle _proportional = TextStyle(
    fontSize: 13,
    height: 1.35,
    color: Colors.black87,
  );

  @override
  Widget build(BuildContext context) {
    final language = document.language;
    final painter = _RowPainter(
      base: language.printsAsImage ? _proportional : _mono,
      rtl: language.direction == TextDirection.rtl,
    );

    return Directionality(
      textDirection: language.direction,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
          border: Border.all(color: const Color(0xFFE0E0E0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in buildReceiptLayout(document)) painter.row(row),
          ],
        ),
      ),
    );
  }
}

/// Builds the widget for each layout row in one receipt's style and
/// direction.
class _RowPainter {
  const _RowPainter({required this.base, required this.rtl});

  final TextStyle base;

  /// The receipt reads right to left: its start side is the right.
  final bool rtl;

  // Each piece of text keeps its own direction (see [_text]), so alignment is
  // given in absolute terms from the receipt's direction.
  TextAlign get _startAlign => rtl ? TextAlign.right : TextAlign.left;
  TextAlign get _endAlign => rtl ? TextAlign.left : TextAlign.right;

  Widget row(ReceiptRow row) => switch (row) {
    ReceiptRuleRow() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        '-' * 40,
        maxLines: 1,
        overflow: TextOverflow.clip,
        textDirection: TextDirection.ltr,
        style: ReceiptPreview._mono.copyWith(color: Colors.black38),
      ),
    ),
    ReceiptTextRow() => Padding(
      padding: EdgeInsetsDirectional.only(start: row.indent ? 16 : 0),
      child: _text(
        row.text,
        _style(row.size, row.bold),
        align: row.centered ? TextAlign.center : _startAlign,
      ),
    ),
    ReceiptPairRow() => _pair(row),
  };

  /// An item or totals line keeps its amount whole and lets the label wrap;
  /// a payment detail keeps its short label whole and lets the value wrap.
  Widget _pair(ReceiptPairRow row) {
    final style = _style(row.size, row.bold);
    final detail = row.kind == ReceiptPairKind.detail;
    final start = _text(row.start, style, align: _startAlign);
    final end = _text(row.end, style, align: _endAlign);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: 1,
        bottom: 1,
        start: detail ? 16 : 0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: detail
            ? [start, const SizedBox(width: 8), Expanded(child: end)]
            : [Expanded(child: start), const SizedBox(width: 8), end],
      ),
    );
  }

  /// [text] in its own direction (see [hasRtlLetters]) so an amount keeps
  /// its minus sign and digits in order inside a Hebrew receipt.
  static Widget _text(
    String text,
    TextStyle style, {
    required TextAlign align,
  }) {
    return Text(
      text,
      style: style,
      textAlign: align,
      textDirection: hasRtlLetters(text)
          ? TextDirection.rtl
          : TextDirection.ltr,
    );
  }

  TextStyle _style(ReceiptTextSize size, bool bold) => base.copyWith(
    fontSize: switch (size) {
      ReceiptTextSize.small => 11,
      ReceiptTextSize.normal => null,
      ReceiptTextSize.large => 16,
    },
    color: size == ReceiptTextSize.small ? Colors.black54 : null,
    fontWeight: bold || size == ReceiptTextSize.large
        ? FontWeight.w700
        : FontWeight.w400,
  );
}
