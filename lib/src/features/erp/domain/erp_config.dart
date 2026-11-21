/// The ERP a kiosk posts its sales to.
enum ErpVendor {
  /// No ERP integration — sales stay local + BE only (the pre-ERP behavior).
  none,

  /// OTECH (`api.otech.co.il`), via its JSON web-service API.
  otech;

  static ErpVendor fromName(String? name) {
    switch (name?.trim().toLowerCase()) {
      case 'otech':
        return ErpVendor.otech;
      default:
        return ErpVendor.none;
    }
  }
}

/// Which local-catalog fields supply the ERP's item / color / size codes.
///
/// The kiosk's catalog is the source of truth for codes (it is synced from the
/// backend on change); this map tells the connector where each code lives. A
/// value is either a first-class [CatalogItem] field — `model`, `barcode`,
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

/// ERP integration settings carried on a [Kiosk] (`erp_config`).
///
/// Delivered by the backend with the kiosk and cached with it in secure
/// storage — the ERP credentials are therefore never part of the build, the
/// `.env` file, or source control. [toString] redacts them so they can't leak
/// into logs.
///
/// ```json
/// "erp_config": {
///   "vendor": "otech",
///   "enabled": true,
///   "base_url": "https://api.otech.co.il:21443/webservice",
///   "username": "…", "password": "…",
///   "cash_account": 13,
///   "warehouse": "01",
///   "vat_pct": 18,
///   "sales_code": 7,
///   "reference_prefix": "K05",
///   "send_invoice_sms": true,
///   "timeout_seconds": 15,
///   "field_map": {"item_code": "model", "color_code": "color_code", …}
/// }
/// ```
class ErpConfig {
  const ErpConfig({
    this.vendor = ErpVendor.none,
    this.enabled = false,
    this.baseUrl = defaultOtechBaseUrl,
    this.username = '',
    this.password = '',
    this.cashAccount,
    this.warehouse = '',
    this.vatPct,
    this.salesCode,
    this.referencePrefix,
    this.sendInvoiceSms = true,
    this.timeout = defaultTimeout,
    this.fieldMap = const ErpFieldMap(),
  });

  static const String defaultOtechBaseUrl =
      'https://api.otech.co.il:21443/webservice';
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// Max length of the ERP sale reference (OTECH `doc_asm`).
  static const int referenceMaxLength = 15;

  /// Max length of [referencePrefix]: prefix + `yyMMdd` (6) + seq (6) ≤ 15.
  static const int referencePrefixMaxLength = 3;

  final ErpVendor vendor;
  final bool enabled;
  final String baseUrl;
  final String username;
  final String password;

  /// The till's customer account in the ERP (OTECH `doc_num_lak`).
  final int? cashAccount;

  /// Store/warehouse code the sale is drawn from (OTECH `doc_mach`, ≤ 3 chars).
  final String warehouse;

  /// VAT percentage the prices include. Required — never assumed in code (the
  /// rate changes over time and is 0 in Eilat).
  final double? vatPct;

  /// Optional salesperson code (OTECH `doc_kod_sales`).
  final int? salesCode;

  /// Per-kiosk prefix of the ERP sale reference, unique across the tenant's
  /// kiosks (≤ [referencePrefixMaxLength] chars). Null → derived from the kiosk
  /// id (see [referencePrefixFor]).
  final String? referencePrefix;

  /// Whether SMS receipts are sent as the ERP's own invoice SMS (with its PDF
  /// link) instead of the kiosk's generic SMS path.
  final bool sendInvoiceSms;

  /// Per-request HTTP timeout.
  final Duration timeout;

  final ErpFieldMap fieldMap;

  /// Configured enough to post a sale.
  bool get isConfigured =>
      enabled &&
      vendor != ErpVendor.none &&
      Uri.tryParse(baseUrl)?.hasScheme == true &&
      username.isNotEmpty &&
      password.isNotEmpty &&
      cashAccount != null &&
      warehouse.isNotEmpty &&
      warehouse.length <= 3 &&
      vatPct != null &&
      vatPct! >= 0;

  /// The reference prefix for the kiosk with backend id [kioskId]: the
  /// configured [referencePrefix], else the id zero-padded to 3 digits. Returns
  /// null when neither fits in [referencePrefixMaxLength] characters.
  String? referencePrefixFor(int kioskId) {
    final configured = referencePrefix?.trim();
    final prefix = (configured != null && configured.isNotEmpty)
        ? configured
        : kioskId.toString().padLeft(referencePrefixMaxLength, '0');
    return prefix.length <= referencePrefixMaxLength ? prefix : null;
  }

  factory ErpConfig.fromJson(Map<String, dynamic> json) {
    final rawMap = json['field_map'];
    final timeoutSeconds = (json['timeout_seconds'] as num?)?.toInt();
    return ErpConfig(
      vendor: ErpVendor.fromName(json['vendor'] as String?),
      enabled: json['enabled'] as bool? ?? true,
      baseUrl: (json['base_url'] as String?)?.trim().isNotEmpty == true
          ? (json['base_url'] as String).trim()
          : defaultOtechBaseUrl,
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
      cashAccount: _toInt(json['cash_account']),
      warehouse: json['warehouse']?.toString().trim() ?? '',
      vatPct: (json['vat_pct'] as num?)?.toDouble(),
      salesCode: _toInt(json['sales_code']),
      referencePrefix: json['reference_prefix'] as String?,
      sendInvoiceSms: json['send_invoice_sms'] as bool? ?? true,
      timeout: timeoutSeconds != null && timeoutSeconds > 0
          ? Duration(seconds: timeoutSeconds)
          : defaultTimeout,
      fieldMap: rawMap is Map<String, dynamic>
          ? ErpFieldMap.fromJson(rawMap)
          : const ErpFieldMap(),
    );
  }

  /// Full JSON, credentials included — used only to persist the kiosk to
  /// secure storage. Never log this.
  Map<String, dynamic> toJson() => {
    'vendor': vendor.name,
    'enabled': enabled,
    'base_url': baseUrl,
    'username': username,
    'password': password,
    'cash_account': cashAccount,
    'warehouse': warehouse,
    'vat_pct': vatPct,
    'sales_code': salesCode,
    'reference_prefix': referencePrefix,
    'send_invoice_sms': sendInvoiceSms,
    'timeout_seconds': timeout.inSeconds,
    'field_map': fieldMap.toJson(),
  };

  static int? _toInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  @override
  String toString() =>
      'ErpConfig{vendor: ${vendor.name}, enabled: $enabled, '
      'baseUrl: $baseUrl, user: ${username.isEmpty ? '-' : '***'}, '
      'cashAccount: $cashAccount, warehouse: $warehouse, vatPct: $vatPct, '
      'configured: $isConfigured}';

  @override
  bool operator ==(Object other) =>
      other is ErpConfig &&
      other.vendor == vendor &&
      other.enabled == enabled &&
      other.baseUrl == baseUrl &&
      other.username == username &&
      other.password == password &&
      other.cashAccount == cashAccount &&
      other.warehouse == warehouse &&
      other.vatPct == vatPct &&
      other.salesCode == salesCode &&
      other.referencePrefix == referencePrefix &&
      other.sendInvoiceSms == sendInvoiceSms &&
      other.timeout == timeout &&
      other.fieldMap == fieldMap;

  @override
  int get hashCode => Object.hash(
    vendor,
    enabled,
    baseUrl,
    username,
    password,
    cashAccount,
    warehouse,
    vatPct,
    salesCode,
    referencePrefix,
    sendInvoiceSms,
    timeout,
    fieldMap,
  );
}
