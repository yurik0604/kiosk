import 'package:intl/intl.dart';

import 'receipt_document.dart';
import 'receipt_strings.dart';

/// Type size of a receipt row: printer Font B, Font A, or double width and
/// height.
enum ReceiptTextSize { small, normal, large }

/// How a two-column row shares the width.
enum ReceiptPairKind {
  /// An item line: the name takes the room, the price stays short.
  item,

  /// A totals line (subtotal, discount, total, the amount paid).
  amount,

  /// A payment detail: a short label, the value takes the room.
  detail,
}

/// One row of a laid-out receipt. The layout is built once from a
/// [ReceiptDocument] in its language ([buildReceiptLayout]) and drawn by
/// every renderer — the printer's text mode, the printed image (Hebrew) and
/// the on-screen preview — so they can't drift apart.
///
/// "Start" and "end" follow the receipt language's direction: in Hebrew the
/// start is the right side.
sealed class ReceiptRow {
  const ReceiptRow();
}

/// A line of text, at the start side or centered.
final class ReceiptTextRow extends ReceiptRow {
  const ReceiptTextRow(
    this.text, {
    this.centered = false,
    this.bold = false,
    this.indent = false,
    this.size = ReceiptTextSize.normal,
  });

  final String text;
  final bool centered;
  final bool bold;

  /// Set in from the start side (an item's barcode/variant line).
  final bool indent;
  final ReceiptTextSize size;
}

/// A label at the start side and a value at the end side.
final class ReceiptPairRow extends ReceiptRow {
  const ReceiptPairRow(
    this.start,
    this.end, {
    required this.kind,
    this.bold = false,
    this.size = ReceiptTextSize.normal,
  });

  final String start;
  final String end;
  final ReceiptPairKind kind;
  final bool bold;
  final ReceiptTextSize size;
}

/// A dashed separator.
final class ReceiptRuleRow extends ReceiptRow {
  const ReceiptRuleRow();
}

/// The rows of [doc], in print order, in its language.
List<ReceiptRow> buildReceiptLayout(ReceiptDocument doc) {
  final s = ReceiptStrings.of(doc.language);
  final rows = <ReceiptRow>[];

  // ---- Header -----------------------------------------------------------
  if (doc.storeName.isNotEmpty) {
    rows.add(
      ReceiptTextRow(
        doc.storeName,
        centered: true,
        bold: true,
        size: ReceiptTextSize.large,
      ),
    );
  }
  if (doc.storeLocation.isNotEmpty) {
    rows.add(ReceiptTextRow(doc.storeLocation, centered: true));
  }
  if (doc.isExchangeSlip) {
    rows.add(ReceiptTextRow(s.exchangeSlip, centered: true, bold: true));
  }
  rows.add(
    ReceiptTextRow(
      DateFormat(s.datePattern).format(doc.timestamp),
      centered: true,
    ),
  );
  final receiptNo = doc.receiptNumber;
  if (receiptNo != null && receiptNo.isNotEmpty) {
    rows.add(ReceiptTextRow('${s.receiptNo} $receiptNo', centered: true));
  }
  rows.add(const ReceiptRuleRow());

  // ---- Line items -------------------------------------------------------
  for (final line in doc.lines) {
    if (doc.isExchangeSlip) {
      // Price-less gift receipt: the name, then barcode + variant.
      rows.add(ReceiptTextRow(line.name, bold: true));
    } else {
      rows.add(
        ReceiptPairRow(
          line.name,
          doc.formatAmount(line.price),
          kind: ReceiptPairKind.item,
        ),
      );
    }
    final sub = [
      if (line.barcode.isNotEmpty) line.barcode,
      if (line.variant.isNotEmpty) line.variant,
    ].join('   ');
    if (sub.isNotEmpty) {
      rows.add(
        ReceiptTextRow(
          sub,
          indent: true,
          size: doc.isExchangeSlip
              ? ReceiptTextSize.normal
              : ReceiptTextSize.small,
        ),
      );
    }
  }

  // ---- Totals (none on exchange slips) ----------------------------------
  if (!doc.isExchangeSlip) {
    rows.add(const ReceiptRuleRow());
    if (doc.hasMemberDiscount) {
      rows
        ..add(
          ReceiptPairRow(
            s.subtotal,
            doc.formatAmount(doc.subtotal),
            kind: ReceiptPairKind.amount,
          ),
        )
        ..add(
          ReceiptPairRow(
            s.memberDiscount,
            // Negated so it prints as a deduction, e.g. -ILS 27.88.
            doc.formatAmount(-doc.memberDiscount),
            kind: ReceiptPairKind.amount,
          ),
        );
    }
    rows
      ..add(
        ReceiptPairRow(
          s.total,
          doc.formatAmount(doc.total),
          kind: ReceiptPairKind.amount,
          bold: true,
          size: ReceiptTextSize.large,
        ),
      )
      ..add(const ReceiptRuleRow());
  }

  // ---- Payment (what paid the total; none on exchange slips) ------------
  final payment = doc.printedPayment;
  if (payment != null) {
    rows
      ..add(ReceiptTextRow(s.payment, bold: true))
      ..add(
        ReceiptPairRow(
          s.method(payment.method),
          doc.formatAmount(payment.amount),
          kind: ReceiptPairKind.amount,
        ),
      );
    ReceiptPairRow detail(String label, String value) =>
        ReceiptPairRow(label, value, kind: ReceiptPairKind.detail);
    final first = payment.firstPayment;
    final other = payment.otherPayment;
    final entryMode = payment.entryMode;
    final installments =
        payment.isSplit && payment.creditTerms != ReceiptCreditTerms.credit;
    rows.addAll([
      if (payment.cardLabel.isNotEmpty) detail(s.card, payment.cardLabel),
      if (entryMode != null) detail(s.entry, s.entryMode(entryMode)),
      if (payment.isSplit)
        payment.creditTerms == ReceiptCreditTerms.credit
            ? detail(s.creditPayments, '${payment.payments}')
            : detail(s.payments, s.interestFree(payment.payments)),
      if (installments && first != null)
        detail(s.firstPayment, doc.formatAmount(first)),
      if (installments && other != null)
        detail(s.thenPayments(payment.payments - 1), doc.formatAmount(other)),
      if (payment.approvalCode.isNotEmpty)
        detail(s.approvalCode, payment.approvalCode),
      if (payment.voucherNumber.isNotEmpty)
        detail(s.voucherNo, payment.voucherNumber),
      if (payment.terminalId.isNotEmpty) detail(s.terminal, payment.terminalId),
      if (payment.transactionUid.isNotEmpty)
        detail(s.uid, payment.transactionUid),
      if (payment.isDemo) ReceiptTextRow(s.demo, centered: true, bold: true),
      const ReceiptRuleRow(),
    ]);
  }

  // ---- Footer -----------------------------------------------------------
  final ref = doc.transactionId;
  if (ref != null && ref.isNotEmpty) {
    rows.add(ReceiptTextRow('${s.ref} $ref', centered: true));
  }
  rows.add(
    ReceiptTextRow(
      doc.isExchangeSlip ? s.slipFooter : s.thankYou,
      centered: true,
      bold: true,
    ),
  );
  return rows;
}
