import 'dart:convert';

import '../domain/transaction_enums.dart';
import '../domain/txn_line_item.dart';
import '../domain/txn_payment.dart';
import '../domain/txn_record.dart';

/// Builds the sale report a kiosk sends to the backend
/// (`POST v1/kiosks/me/sales/`, see `pos.serializers.SaleIngestSerializer`).
///
/// Pure: a function of the persisted [TxnRecord] only, so every report of a
/// sale — at approval, after the receipt, from crash recovery, from a staff
/// resend — describes the same lines with the same ERP codes (frozen on the
/// lines at checkout).
///
/// Money is computed in integer agorot and sent as 2-decimal strings: the
/// backend checks to the agora that every line is `unit × qty − discount`, that
/// the lines add up to the grand total and that the approved tenders do too.
class SalePayload {
  const SalePayload._();

  static const int schemaVersion = 2;

  /// Why a sale of an earlier app version isn't sent on its own.
  static const String legacyNote =
      'Recorded by an earlier app version (simulated payment): not sent '
      'automatically.';

  /// Whether [payloadJson] is a report in this format.
  static bool isCurrent(String payloadJson) =>
      _decodeMap(payloadJson)['lines'] is List;

  static Map<String, dynamic> build(TxnRecord r, {String? appVersion}) {
    final lines = r.items.toList(growable: false);
    var subtotal = 0;
    var discountTotal = 0;
    var grandTotal = 0;
    final lineJson = <Map<String, dynamic>>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final unit = toMinor(line.unitPrice);
      final discount = toMinor(line.lineDiscount);
      final gross = unit * line.quantity;
      final total = gross - discount;
      subtotal += gross;
      discountTotal += discount;
      grandTotal += total;
      lineJson.add(_line(i, line, unit, discount, total, r.memberDiscountPct));
    }

    final payments = r.payments.toList(growable: false)
      ..sort((a, b) => a.paymentSequence.compareTo(b.paymentSequence));
    final delivery = r.receiptDelivery;
    final phone = r.shopperPhone?.trim();

    return {
      'schema_version': schemaVersion,
      'uuid': r.uuid,
      'receipt_number': r.receiptNumber,
      'status': r.status == TxnStatus.completed ? 'completed' : 'approved',
      'currency': r.currencyCode.isEmpty ? 'ILS' : r.currencyCode,
      'approved_at': (r.approvedAt ?? r.createdAt).toUtc().toIso8601String(),
      'completed_at': r.completedAt?.toUtc().toIso8601String(),
      'subtotal': money(subtotal),
      'discount_total': money(discountTotal),
      'grand_total': money(grandTotal),
      'member_id': r.memberId,
      'member_name': r.memberFullName,
      'shopper_phone': phone,
      'receipt_delivery': delivery.name,
      'sms_phone': delivery == TxnReceiptDelivery.sms ? phone : null,
      'lines': lineJson,
      'payments': [for (final p in payments) _payment(p)],
      'app_version': appVersion ?? r.appVersion,
    };
  }

  static Map<String, dynamic> _line(
    int index,
    TxnLineItem line,
    int unit,
    int discount,
    int total,
    double memberPct,
  ) {
    final codes = line.erpItemCode.isEmpty
        ? null
        : {
            'item_code': line.erpItemCode,
            'color_code': line.erpColorCode,
            'color_desc': line.erpColorDesc,
            'size_code': line.erpSizeCode,
            'size_desc': line.erpSizeDesc,
          };
    return {
      'line_no': index,
      'epc': line.epc,
      'barcode': line.barcode,
      'catalog_id': line.catalogId > 0 ? line.catalogId : null,
      'product_name': line.productName,
      'model': line.model,
      'variant': line.variantLabel,
      'attrs': _decodeMap(line.attrsJson),
      'quantity': line.quantity,
      'unit_price': money(unit),
      'discount': money(discount),
      'discount_pct': discount > 0 ? memberPct.toStringAsFixed(2) : '0.00',
      'line_total': money(total),
      'erp_codes': codes,
    };
  }

  static Map<String, dynamic> _payment(TxnPayment p) => {
    'sequence': p.paymentSequence,
    'method': switch (p.method) {
      TxnPaymentMethod.creditCard => 'credit_card',
      TxnPaymentMethod.giftCard => 'gift_card',
      TxnPaymentMethod.unknown => 'unknown',
    },
    'amount': money(toMinor(p.amount)),
    'currency': p.currencyCode.isEmpty ? 'ILS' : p.currencyCode,
    'approved': p.approved,
    'terminal_response': _decodeMap(p.terminalResponseJson),
  };

  static int toMinor(double major) => (major * 100).round();

  /// `1234` → `"12.34"`.
  static String money(int minor) => (minor / 100).toStringAsFixed(2);

  static Map<String, dynamic> _decodeMap(String json) {
    try {
      final decoded = jsonDecode(json);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}
