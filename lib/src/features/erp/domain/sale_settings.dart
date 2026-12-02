import 'package:flutter/foundation.dart';

import '../../transaction/domain/transaction_enums.dart';
import '../data/erp_item_code_resolver.dart';

/// Which local-catalog fields supply the ERP's item / color / size codes.
///
/// The kiosk's catalog is the source of truth for codes (it is synced from the
/// backend on change); this map — published by the backend
/// (`sale_settings.item_code_map`) — says where each code lives. A value is either a first-class [CatalogItem] field — `model`, `barcode`,
/// `name` — or a key in the item's free-form `attrs`.
///
/// Color values in the catalog are often "code name" pairs (e.g. `002 שחור`);
/// when the dedicated code attribute is absent the code is taken from the
/// leading token of the description attribute (see `ErpItemCodeResolver`).
class ErpFieldMap {
  const ErpFieldMap({
    this.itemCode = 'model',
    this.colorCode = 'color_code',
    this.colorDesc = 'color',
    this.sizeCode = 'size_code',
    this.sizeDesc = 'size',
    this.defaultColorCode,
    this.defaultSizeCode,
  });

  final String itemCode;
  final String colorCode;
  final String colorDesc;
  final String sizeCode;
  final String sizeDesc;

  /// Code to send when an item has no color (e.g. `"00"`). Null → an item
  /// without a color is rejected at pre-flight.
  final String? defaultColorCode;

  /// Code to send when an item has no size (e.g. `"00"`). Null → an item
  /// without a size is rejected at pre-flight.
  final String? defaultSizeCode;

  factory ErpFieldMap.fromJson(Map<String, dynamic> json) {
    String pick(String key, String fallback) {
      final v = json[key];
      return v is String && v.trim().isNotEmpty ? v.trim() : fallback;
    }

    String? optional(String key) {
      final v = json[key];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    const d = ErpFieldMap();
    return ErpFieldMap(
      itemCode: pick('item_code', d.itemCode),
      colorCode: pick('color_code', d.colorCode),
      colorDesc: pick('color_desc', d.colorDesc),
      sizeCode: pick('size_code', d.sizeCode),
      sizeDesc: pick('size_desc', d.sizeDesc),
      defaultColorCode: optional('default_color_code'),
      defaultSizeCode: optional('default_size_code'),
    );
  }

  Map<String, dynamic> toJson() => {
    'item_code': itemCode,
    'color_code': colorCode,
    'color_desc': colorDesc,
    'size_code': sizeCode,
    'size_desc': sizeDesc,
    'default_color_code': defaultColorCode,
    'default_size_code': defaultSizeCode,
  };

  @override
  bool operator ==(Object other) =>
      other is ErpFieldMap &&
      other.itemCode == itemCode &&
      other.colorCode == colorCode &&
      other.colorDesc == colorDesc &&
      other.sizeCode == sizeCode &&
      other.sizeDesc == sizeDesc &&
      other.defaultColorCode == defaultColorCode &&
      other.defaultSizeCode == defaultSizeCode;

  @override
  int get hashCode => Object.hash(
    itemCode,
    colorCode,
    colorDesc,
    sizeCode,
    sizeDesc,
    defaultColorCode,
    defaultSizeCode,
  );
}

/// What this kiosk needs to know about its group's sales settings, published by
/// the backend on the kiosk (`sale_settings`).
///
/// The backend is the system of record for sales and the only place that talks
/// to the ERP; the kiosk never holds ERP credentials. Every sale is reported to
/// the backend whether or not an ERP exists. The kiosk also:
/// - offers only the [tenders];
/// - when [erp], resolves every line's ERP codes from its local catalog with
///   [fieldMap] BEFORE the card is charged (pre-flight) and sends them with the
///   sale, and waits briefly at checkout for the ERP invoice number;
/// - leaves SMS receipts to the ERP's own invoice SMS when [invoiceSms].
///
/// ```json
/// "sale_settings": {
///   "erp": true,
///   "invoice_sms": true,
///   "tenders": ["credit_card"],
///   "item_code_map": {"item_code": "model", "color_code": "color_code"}
/// }
/// ```
class SaleSettings {
  const SaleSettings({
    this.erp = false,
    this.invoiceSms = false,
    this.tenders = allTenders,
    this.fieldMap,
  });

  static const Set<TxnPaymentMethod> allTenders = {
    TxnPaymentMethod.creditCard,
    TxnPaymentMethod.giftCard,
  };

  /// Nothing published (an older backend): no ERP, every tender.
  static const SaleSettings none = SaleSettings();

  /// The group's hooks tell its ERP about every sale, so an invoice number may
  /// come back.
  final bool erp;

  /// SMS receipts are sent by the ERP (via the backend), not by the kiosk.
  final bool invoiceSms;

  /// The payment methods to offer.
  final Set<TxnPaymentMethod> tenders;

  /// Where each ERP code lives in the catalog; null when the group maps none
  /// (its ERP needs no item codes).
  final ErpFieldMap? fieldMap;

  /// Whether a tender of [method] may be offered at checkout.
  bool supportsTender(TxnPaymentMethod method) => tenders.contains(method);

  /// The resolver of each line's ERP codes; null when none are needed.
  ErpItemCodeResolver? get resolver {
    final map = fieldMap;
    return erp && map != null ? ErpItemCodeResolver(map) : null;
  }

  /// Pre-flight: the items whose ERP codes can't be resolved. Empty when none
  /// are needed.
  List<ErpItemIssue> preflight(Iterable<ErpItemSource> items) {
    final codes = resolver;
    if (codes == null) return const [];
    return [for (final item in items) ?codes.resolve(item).issue];
  }

  factory SaleSettings.fromJson(Map<String, dynamic> json) {
    if (json.isEmpty) return none;
    final rawTenders = json['tenders'];
    final rawMap = json['item_code_map'];
    return SaleSettings(
      erp: json['erp'] == true,
      invoiceSms: json['invoice_sms'] == true,
      tenders: rawTenders is List
          ? rawTenders
                .map((t) => _tender(t?.toString()))
                .whereType<TxnPaymentMethod>()
                .toSet()
          : allTenders,
      fieldMap: rawMap is Map<String, dynamic> && rawMap.isNotEmpty
          ? ErpFieldMap.fromJson(rawMap)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'erp': erp,
    'invoice_sms': invoiceSms,
    'tenders': [for (final t in tenders) _tenderName(t)],
    'item_code_map': fieldMap?.toJson() ?? const <String, dynamic>{},
  };

  static TxnPaymentMethod? _tender(String? name) => switch (name) {
    'credit_card' => TxnPaymentMethod.creditCard,
    'gift_card' => TxnPaymentMethod.giftCard,
    _ => null,
  };

  static String _tenderName(TxnPaymentMethod method) => switch (method) {
    TxnPaymentMethod.creditCard => 'credit_card',
    TxnPaymentMethod.giftCard => 'gift_card',
    TxnPaymentMethod.unknown => 'unknown',
  };

  @override
  bool operator ==(Object other) =>
      other is SaleSettings &&
      other.erp == erp &&
      other.invoiceSms == invoiceSms &&
      setEquals(other.tenders, tenders) &&
      other.fieldMap == fieldMap;

  @override
  int get hashCode =>
      Object.hash(erp, invoiceSms, Object.hashAllUnordered(tenders), fieldMap);

  @override
  String toString() =>
      'SaleSettings{erp: $erp, sms: $invoiceSms, '
      'tenders: ${tenders.map((t) => t.name).join(',')}}';
}
