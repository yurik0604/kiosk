import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/receipt_document.dart';

/// A paper-like on-screen preview of a [ReceiptDocument], laid out to mirror what
/// the thermal printer emits: centered header, a monospace item list with the
/// price right-aligned, a totals block, and a footer. Purely presentational.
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

  @override
  Widget build(BuildContext context) {
    final doc = document;
    final date = DateFormat('yyyy-MM-dd  HH:mm').format(doc.timestamp);

    return Container(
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
          if (doc.storeName.isNotEmpty)
            _centered(doc.storeName, bold: true, size: 16),
          if (doc.storeLocation.isNotEmpty) _centered(doc.storeLocation),
          const SizedBox(height: 6),
          _centered(date),
          _divider(),
          for (final line in doc.lines) ...[
            _lineRow(line.name, doc.formatAmount(line.price)),
            if (line.barcode.isNotEmpty || line.variant.isNotEmpty)
              Text(
                '  ${[
                  if (line.barcode.isNotEmpty) line.barcode,
                  if (line.variant.isNotEmpty) line.variant,
                ].join('   ')}',
                style: _mono.copyWith(
                  fontSize: 11,
                  color: Colors.black54,
                ),
              ),
          ],
          _divider(),
          if (doc.hasMemberDiscount) ...[
            _lineRow('Subtotal', doc.formatAmount(doc.subtotal)),
            _lineRow('Member discount', doc.formatAmount(-doc.memberDiscount)),
          ],
          _lineRow('TOTAL', doc.formatAmount(doc.total), bold: true, size: 15),
          _divider(),
          if (doc.transactionId != null && doc.transactionId!.isNotEmpty)
            _centered('Ref: ${doc.transactionId}'),
          const SizedBox(height: 4),
          _centered('Thank you!', bold: true),
        ],
      ),
    );
  }

  Widget _centered(String text, {bool bold = false, double? size}) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: _mono.copyWith(
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        fontSize: size,
      ),
    );
  }

  Widget _lineRow(
    String label,
    String amount, {
    bool bold = false,
    double? size,
  }) {
    final style = _mono.copyWith(
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      fontSize: size,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Text(amount, style: style),
        ],
      ),
    );
  }

  Widget _divider() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          '-' * 40,
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: _mono.copyWith(color: Colors.black38),
        ),
      );
}
