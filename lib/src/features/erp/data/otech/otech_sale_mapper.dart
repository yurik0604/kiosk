import 'dart:convert';

import '../../../transaction/domain/transaction_enums.dart';
import '../../../transaction/domain/txn_line_item.dart';
import '../../../transaction/domain/txn_payment.dart';
import '../../../transaction/domain/txn_record.dart';
import '../../domain/card_approval.dart';
import '../../domain/erp_config.dart';
import '../../domain/erp_failure.dart';
import '../erp_item_code_resolver.dart';

/// Builds the OTECH `SaveSale` request (spec §3.22) for an approved
/// [TxnRecord], in "already paid" mode: `CreditPaid = true`, the card tender in
/// `AshraiLst`, an empty `SaveForShvaLst` (OTECH does not clear the card — the
/// kiosk's EMV terminal already did), and `UniqueDocAsm = true` so the sale
/// reference makes retries idempotent.
///
/// Pure and deterministic. All money math runs in integer agorot (minor
/// units) and is converted to decimals only at serialization, so the document
/// totals always add up exactly — OTECH rejects documents whose totals don't.
///
/// The output carries NO credentials; [OtechApiClient] injects them at send
/// time, so the payload can be persisted in the outbox.
class OtechSaleMapper {
  OtechSaleMapper(this._config)
    : _resolver = ErpItemCodeResolver(_config.fieldMap);

  final ErpConfig _config;
  final ErpItemCodeResolver _resolver;

  /// OTECH document type for an invoice-receipt.
  static const String docSug = 'E';

  /// Builds the request. Throws [ErpException] ([ErpFailureKind.data]) when the
  /// record can't be expressed as an OTECH sale.
  Map<String, dynamic> buildSaveSaleCommand(TxnRecord record) {
    final reference = record.erpReference;
    if (reference == null || reference.isEmpty) {
      throw const ErpException(ErpFailureKind.data, 'missing sale reference');
    }
    if (reference.length > ErpConfig.referenceMaxLength) {
      throw ErpException(
        ErpFailureKind.data,
        'sale reference too long: $reference',
      );
    }
    final cashAccount = _config.cashAccount;
    final vatPct = _config.vatPct;
    if (cashAccount == null || vatPct == null || _config.warehouse.isEmpty) {
      throw const ErpException(
        ErpFailureKind.config,
        'erp_config incomplete (cash_account/vat/warehouse)',
      );
    }
    if (record.items.isEmpty) {
      throw const ErpException(ErpFailureKind.data, 'sale has no items');
    }

    // --- Lines -------------------------------------------------------------
    final items = <Map<String, dynamic>>[];
    var brutoMinor = 0;
    var hanMinor = 0;
    var payMinor = 0;
    var totalQty = 0;
    final lines = record.items.toList(growable: false);
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final resolution = _resolver.resolve(sourceForLine(line));
      final codes = resolution.codes;
      if (codes == null) {
        throw ErpException(
          ErpFailureKind.data,
          'item not mappable: ${resolution.issue}',
        );
      }
      final qty = line.quantity;
      final unitMinor = toMinor(line.unitPrice);
      final lineHanMinor = toMinor(line.lineDiscount);
      final lineGrossMinor = unitMinor * qty;
      final lineTotalMinor = lineGrossMinor - lineHanMinor;
      brutoMinor += lineGrossMinor;
      hanMinor += lineHanMinor;
      payMinor += lineTotalMinor;
      totalQty += qty;

      items.add({
        'itm_sug': docSug,
        'itm_num': i,
        'itm_parit': codes.itemCode,
        'itm_zeva': codes.colorCode,
        'itm_godel': codes.sizeCode,
        'itm_mach': _config.warehouse,
        'itm_qnt': qty.toDouble(),
        'itm_unit_price': fromMinor(unitMinor),
        'itm_ahuz_han': lineHanMinor > 0 ? record.memberDiscountPct : 0,
        'itm_han': fromMinor(lineHanMinor),
        'itm_colel_maam': '1',
        'itm_teur_par': truncate(line.productName, 35),
        'itm_total': fromMinor(lineTotalMinor),
        'itm_zeva_desc': codes.colorDesc,
        'itm_godel_desc': codes.sizeDesc,
      });
    }

    // --- Tenders -------------------------------------------------------------
    final approved = record.payments.where((p) => p.approved).toList()
      ..sort((a, b) => a.paymentSequence.compareTo(b.paymentSequence));
    final unsupported = approved.where(
      (p) => p.method != TxnPaymentMethod.creditCard,
    );
    if (unsupported.isNotEmpty) {
      throw ErpException(
        ErpFailureKind.data,
        'tender not supported by OTECH: ${unsupported.first.method.name}',
      );
    }
    final ashrai = approved.map(_ashraiFor).toList(growable: false);
    final tenderedMinor = approved.fold<int>(
      0,
      (sum, p) => sum + toMinor(p.amount),
    );
    if (tenderedMinor != payMinor) {
      throw ErpException(
        ErpFailureKind.data,
        'tendered ${fromMinor(tenderedMinor)} != lines total ${fromMinor(payMinor)}',
      );
    }

    // --- Document --------------------------------------------------------------
    // VAT is split at document level from the VAT-inclusive total.
    final vatMinor = (payMinor * vatPct / (100 + vatPct)).round();
    final docDate = formatIsoWithOffset(record.approvedAt ?? record.createdAt);

    final tehuda = <String, dynamic>{
      'doc_sug': docSug,
      'doc_num_lak': cashAccount,
      if (record.memberFullName?.trim().isNotEmpty == true)
        'doc_lak_name': truncate(record.memberFullName!.trim(), 50),
      if (record.shopperPhone?.trim().isNotEmpty == true)
        'doc_tel_1': truncate(record.shopperPhone!.trim(), 15),
      'doc_date': docDate,
      'doc_date_peraon': docDate,
      'doc_tot_items': fromMinor(payMinor - vatMinor),
      'doc_ahuz_han': 0,
      'doc_han': 0,
      'doc_maam': fromMinor(vatMinor),
      'doc_ahuz_maam': vatPct,
      'doc_pay_sum': fromMinor(payMinor),
      'doc_mach': _config.warehouse,
      'doc_hearot': record.receiptNumber,
      'doc_asm': reference,
      'doc_tot_qnt': totalQty.toDouble(),
      'doc_tot_bruto_with_maam': fromMinor(brutoMinor),
      'doc_kod_sales': ?_config.salesCode,
      'doc_colel_maam': true,
      'doc_sum_han': fromMinor(hanMinor),
    };

    return {
      'SaveSaleDetailsCommand': {
        'Tehuda': tehuda,
        'Items': items,
        'AshraiLst': ashrai,
      },
      'SaveForShvaLst': const <Object>[],
      'CreditPaid': true,
      'UniqueDocAsm': true,
    };
  }

  /// The sale reference (`doc_asm`) inside a payload from
  /// [buildSaveSaleCommand], or null.
  static String? referenceOf(Map<String, dynamic> payload) {
    final command = payload['SaveSaleDetailsCommand'];
    if (command is! Map) return null;
    final tehuda = command['Tehuda'];
    if (tehuda is! Map) return null;
    return tehuda['doc_asm']?.toString();
  }

  /// The document date inside a payload from [buildSaveSaleCommand], or null.
  static DateTime? dateOf(Map<String, dynamic> payload) {
    final command = payload['SaveSaleDetailsCommand'];
    if (command is! Map) return null;
    final tehuda = command['Tehuda'];
    if (tehuda is! Map) return null;
    return DateTime.tryParse(tehuda['doc_date']?.toString() ?? '');
  }

  Map<String, dynamic> _ashraiFor(TxnPayment payment) {
    final approval = CardApproval.fromTerminalResponse(
      _decodeMap(payment.terminalResponseJson),
    );
    final installments = (approval.installments ?? 1) < 1
        ? 1
        : (approval.installments ?? 1);
    final date = approval.approvedAt ?? payment.createdAt;
    return {
      'ash_sum': fromMinor(toMinor(payment.amount)),
      'ash_num_tash': installments,
      if (installments > 1 && approval.firstPayment != null)
        'ash_tash_1': fromMinor(toMinor(approval.firstPayment!)),
      if (installments > 1 && approval.fixedPayment != null)
        'ash_tash_kav': fromMinor(toMinor(approval.fixedPayment!)),
      'ash_sug_iska': '1', // debit (a sale, not a refund)
      'ash_sug_ash': approval.creditType ?? (installments > 1 ? '8' : '1'),
      'ash_num_ishur': ?approval.approvalNumber,
      'ash_num_sovar': ?approval.voucherNumber,
      if (approval.maskedPan != null)
        'ash_num_card': truncate(approval.maskedPan!, 19),
      'ash_card_mnpik': ?approval.issuerCode,
      'ash_sug_card': ?approval.acquirerCode,
      'ash_kod_bank': ?approval.issuerBankCode,
      if (approval.brandName != null)
        'ash_teur_ash': truncate(approval.brandName!, 20),
      'Ash_date': formatIsoWithOffset(date),
      'Ash_sug_hiyuv': '0', // regular (card present)
      'ash_mat': '1', // ILS
      if (approval.terminalNumber != null)
        'ash_masof_number': truncate(approval.terminalNumber!, 50),
      if (approval.terminalName != null)
        'ash_masof_name': truncate(approval.terminalName!, 50),
      if (approval.terminalVersion != null)
        'ash_masof_version': truncate(approval.terminalVersion!, 50),
    };
  }

  // --- Helpers ----------------------------------------------------------------

  /// The resolver input for a persisted line (codes are resolved from the
  /// line's own catalog snapshot, so later catalog changes don't alter it).
  static ErpItemSource sourceForLine(TxnLineItem line) => ErpItemSource(
    barcode: line.barcode,
    model: line.model,
    name: line.productName,
    attrs: _decodeStringMap(line.attrsJson),
  );

  static int toMinor(double major) => (major * 100).round();

  static double fromMinor(int minor) => minor / 100;

  static String truncate(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  /// ISO-8601 with the local UTC offset and no fraction, as OTECH expects
  /// (`2022-01-25T11:19:18+02:00`). `DateTime.toIso8601String()` omits the
  /// offset for local times, so it's formatted by hand.
  static String formatIsoWithOffset(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final offset = l.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    return '${l.year.toString().padLeft(4, '0')}-${two(l.month)}-${two(l.day)}'
        'T${two(l.hour)}:${two(l.minute)}:${two(l.second)}'
        '$sign${two(abs.inHours)}:${two(abs.inMinutes.remainder(60))}';
  }

  static Map<String, dynamic> _decodeMap(String json) {
    try {
      final decoded = jsonDecode(json);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }

  static Map<String, String> _decodeStringMap(String json) =>
      _decodeMap(json).map((k, v) => MapEntry(k, v?.toString() ?? ''));
}
