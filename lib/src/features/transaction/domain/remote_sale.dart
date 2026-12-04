import '../../erp/domain/erp_sync_status.dart';

/// A sale as the backend holds it (`GET /v1/sales/`): what the kiosk's staff
/// screen shows for sales it has already sent and deleted.
class RemoteSale {
  const RemoteSale({
    required this.id,
    required this.uuid,
    required this.receiptNumber,
    required this.status,
    required this.currency,
    required this.grandTotal,
    required this.itemCount,
    required this.approvedAt,
    this.completedAt,
    this.kioskName = '',
    this.shopperPhone = '',
    this.memberName = '',
    this.receiptDelivery = 'none',
    this.erpStatus = ErpSyncStatus.notRequired,
    this.invoiceNumber,
    this.erpError,
  });

  final int id;
  final String uuid;
  final String receiptNumber;

  /// `approved` or `completed`.
  final String status;
  final String currency;
  final double grandTotal;
  final int itemCount;
  final DateTime approvedAt;
  final DateTime? completedAt;
  final String kioskName;
  final String shopperPhone;
  final String memberName;

  /// `none`, `print` or `sms`.
  final String receiptDelivery;
  final ErpSyncStatus erpStatus;

  /// The ERP's invoice number, once the ERP has the sale.
  final String? invoiceNumber;
  final String? erpError;

  factory RemoteSale.fromJson(Map<String, dynamic> json) {
    final erp = _map(json['erp']);
    return RemoteSale(
      id: (json['id'] as num).toInt(),
      uuid: json['uuid'] as String? ?? '',
      receiptNumber: json['receipt_number'] as String? ?? '',
      status: json['status'] as String? ?? '',
      currency: json['currency'] as String? ?? 'ILS',
      grandTotal: _money(json['grand_total']),
      itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
      approvedAt: _date(json['approved_at']) ?? DateTime(1970),
      completedAt: _date(json['completed_at']),
      kioskName: json['kiosk_name'] as String? ?? '',
      shopperPhone: json['shopper_phone'] as String? ?? '',
      memberName: json['member_name'] as String? ?? '',
      receiptDelivery: json['receipt_delivery'] as String? ?? 'none',
      erpStatus: switch (erp['status']) {
        'pending' => ErpSyncStatus.pending,
        'posted' => ErpSyncStatus.posted,
        'failed' => ErpSyncStatus.failed,
        _ => ErpSyncStatus.notRequired,
      },
      invoiceNumber: _text(erp['invoice_number']),
      erpError: _text(erp['error']),
    );
  }
}

/// One sold item of a [RemoteSaleDetail].
class RemoteSaleLine {
  const RemoteSaleLine({
    required this.lineNo,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.discount,
    required this.lineTotal,
    this.variant = '',
    this.barcode = '',
    this.epc = '',
  });

  final int lineNo;
  final String productName;
  final int quantity;
  final double unitPrice;
  final double discount;
  final double lineTotal;
  final String variant;
  final String barcode;
  final String epc;

  factory RemoteSaleLine.fromJson(Map<String, dynamic> json) => RemoteSaleLine(
    lineNo: (json['line_no'] as num?)?.toInt() ?? 0,
    productName: json['product_name'] as String? ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    unitPrice: _money(json['unit_price']),
    discount: _money(json['discount']),
    lineTotal: _money(json['line_total']),
    variant: json['variant'] as String? ?? '',
    barcode: json['barcode'] as String? ?? '',
    epc: json['epc'] as String? ?? '',
  );
}

/// One payment of a [RemoteSaleDetail].
class RemoteSalePayment {
  const RemoteSalePayment({
    required this.method,
    required this.amount,
    required this.approved,
    this.terminalResponse = const {},
  });

  /// `credit_card`, `gift_card` or `unknown`.
  final String method;
  final double amount;
  final bool approved;

  /// The terminal's approval data (approval number, masked card, …).
  final Map<String, dynamic> terminalResponse;

  factory RemoteSalePayment.fromJson(Map<String, dynamic> json) =>
      RemoteSalePayment(
        method: json['method'] as String? ?? 'unknown',
        amount: _money(json['amount']),
        approved: json['approved'] as bool? ?? false,
        terminalResponse: _map(json['terminal_response']),
      );
}

/// A sale with its items and payments (`GET /v1/sales/{id}/`).
class RemoteSaleDetail {
  const RemoteSaleDetail({
    required this.sale,
    required this.lines,
    required this.payments,
  });

  final RemoteSale sale;
  final List<RemoteSaleLine> lines;
  final List<RemoteSalePayment> payments;

  factory RemoteSaleDetail.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(Object? value) => value is List
        ? value.whereType<Map<String, dynamic>>().toList()
        : const [];
    return RemoteSaleDetail(
      sale: RemoteSale.fromJson(json),
      lines: list(json['lines']).map(RemoteSaleLine.fromJson).toList(),
      payments: list(json['payments']).map(RemoteSalePayment.fromJson).toList(),
    );
  }
}

/// One page of the backend's sales list.
class RemoteSalePage {
  const RemoteSalePage({required this.items, this.nextCursor});

  final List<RemoteSale> items;

  /// Pass back to get the next page; null on the last one.
  final String? nextCursor;
}

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

/// The backend sends money as decimal strings ("132.80").
double _money(Object? value) => switch (value) {
  num n => n.toDouble(),
  String s => double.tryParse(s) ?? 0,
  _ => 0,
};

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

String? _text(Object? value) {
  final s = value?.toString().trim();
  return s == null || s.isEmpty ? null : s;
}
