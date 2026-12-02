import 'transaction_enums.dart';

/// Immutable, Riverpod-free snapshots that the [TransactionRecorder] consumes.
///
/// Keeping the recorder's inputs as plain data (rather than reading providers
/// inside it) makes the write path deterministic and unit-testable, and ensures
/// the values captured are exactly those in effect at the moment of the sale.

/// Who/where context captured once when a transaction begins.
class TxnContextSnapshot {
  const TxnContextSnapshot({
    this.kioskId = 0,
    this.kioskSlug = '',
    this.kioskName = '',
    this.storeLocationId,
    this.storeLocationLabel,
    this.groupId,
    this.tenantId,
    this.tenantSlug,
    this.operatorUserId,
    this.currencyCode = '',
    this.appVersion,
    // Customer
    this.memberId,
    this.memberFullName,
    this.memberTier,
    this.memberDiscountPct = 0,
    this.shopperPhone,
    this.piiConsent = false,
    this.phoneCaptureSource = PhoneCaptureSource.none,
  });

  final int kioskId;
  final String kioskSlug;
  final String kioskName;
  final int? storeLocationId;
  final String? storeLocationLabel;
  final int? groupId;
  final int? tenantId;
  final String? tenantSlug;
  final String? operatorUserId;
  final String currencyCode;
  final String? appVersion;

  final String? memberId;
  final String? memberFullName;
  final String? memberTier;
  final double memberDiscountPct;
  final String? shopperPhone;
  final bool piiConsent;
  final PhoneCaptureSource phoneCaptureSource;

  bool get isAnonymous => memberId == null;
}

/// One cart line captured at checkout.
class TxnLineSnapshot {
  const TxnLineSnapshot({
    this.epc,
    this.barcode = '',
    this.catalogId = 0,
    this.productName = '',
    this.model = '',
    this.variantLabel = '',
    this.attrsJson = '{}',
    this.erpCodes,
    this.quantity = 1,
    this.unitPrice = 0,
    this.lineDiscount = 0,
    this.lineTax = 0,
    this.lineTotal = 0,
  });

  final String? epc;
  final String barcode;
  final int catalogId;
  final String productName;
  final String model;
  final String variantLabel;
  final String attrsJson;

  /// ERP codes resolved for this line at checkout, or null (no ERP).
  final TxnLineErpCodes? erpCodes;
  final int quantity;
  final double unitPrice;
  final double lineDiscount;
  final double lineTax;
  final double lineTotal;
}

/// Monetary totals captured at checkout.
class TxnTotalsSnapshot {
  const TxnTotalsSnapshot({
    this.subtotal = 0,
    this.memberDiscountAmount = 0,
    this.taxTotal = 0,
    this.grandTotal = 0,
  });

  final double subtotal;
  final double memberDiscountAmount;
  final double taxTotal;
  final double grandTotal;
}

/// One tender result from the external terminal, captured at approval.
class TxnPaymentSnapshot {
  const TxnPaymentSnapshot({
    this.method = TxnPaymentMethod.unknown,
    this.amount = 0,
    this.currencyCode = '',
    this.approved = false,
    this.resultReason,
    this.paymentSequence = 0,
    this.terminalResponseJson = '{}',
  });

  final TxnPaymentMethod method;
  final double amount;
  final String currencyCode;
  final bool approved;
  final String? resultReason;
  final int paymentSequence;

  /// The external terminal SDK's raw response, stored verbatim.
  final String terminalResponseJson;
}

/// Receipt outcome captured at finalize.
class TxnReceiptSnapshot {
  const TxnReceiptSnapshot({
    this.delivery = TxnReceiptDelivery.none,
    this.exchangeSlipPrinted = false,
    this.invoiceNumber,
    this.smsPhone,
  });

  final TxnReceiptDelivery delivery;
  final bool exchangeSlipPrinted;
  final String? invoiceNumber;

  /// The phone the receipt SMS went to, when [delivery] is SMS. It may have
  /// been entered at the delivery step (after the record began), so it is
  /// captured here too.
  final String? smsPhone;
}

/// ERP item / colour / size codes of one line.
class TxnLineErpCodes {
  const TxnLineErpCodes({
    required this.itemCode,
    required this.colorCode,
    required this.colorDesc,
    required this.sizeCode,
    required this.sizeDesc,
  });

  final String itemCode;
  final String colorCode;
  final String colorDesc;
  final String sizeCode;
  final String sizeDesc;
}
