import 'display_currency.dart';

/// Encoding standard for RFID tags.
enum EncodingStandard {
  gs1,
  lululemon,
  xcode;

  String get displayName {
    switch (this) {
      case EncodingStandard.gs1:
        return 'GS1';
      case EncodingStandard.lululemon:
        return 'Lululemon';
      case EncodingStandard.xcode:
        return 'XCode';
    }
  }

  String toJson() {
    switch (this) {
      case EncodingStandard.gs1:
        return 'GS1';
      case EncodingStandard.lululemon:
        return 'Lululemon';
      case EncodingStandard.xcode:
        return 'XCode';
    }
  }

  static EncodingStandard fromJson(String? value) {
    switch (value?.toLowerCase()) {
      case 'lululemon':
        return EncodingStandard.lululemon;
      case 'xcode':
        return EncodingStandard.xcode;
      case 'gs1':
      default:
        return EncodingStandard.gs1;
    }
  }
}

/// The group's `group_settings` object.
class GroupSettings {
  final List<String> barcodeStandards;
  final List<String> customerPrefixes;
  final int prefixLength;
  final List<String> displayCatalogData;
  final List<String> displayCatalogDataOpt;
  final String tagAccessPassword;
  final bool useSmartZones;
  final EncodingStandard encodingStandard;
  final int customerXcodePrefix;

  /// The group's display currency (`display_currency`): code, symbol, name and
  /// symbol position. Drives price/receipt formatting.
  final DisplayCurrency displayCurrency;

  /// Currency symbol for price display, defaulting to ₪. Kept for back-compat;
  /// prefer [displayCurrency] for full code/position-aware formatting.
  String get currencySymbol => displayCurrency.symbol;

  const GroupSettings({
    required this.barcodeStandards,
    required this.customerPrefixes,
    required this.prefixLength,
    required this.displayCatalogData,
    required this.displayCatalogDataOpt,
    required this.tagAccessPassword,
    required this.useSmartZones,
    required this.encodingStandard,
    required this.customerXcodePrefix,
    this.displayCurrency = DisplayCurrency.ils,
  });

  factory GroupSettings.fromJson(Map<String, dynamic> json) {
    List<String> strList(dynamic value) => (value as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();

    return GroupSettings(
      barcodeStandards: strList(json['barcode_standards']),
      customerPrefixes: strList(json['customer_prefixes']),
      prefixLength: json['prefix_length'] as int? ?? 0,
      displayCatalogData: strList(json['display_catalog_data']),
      displayCatalogDataOpt: strList(json['display_catalog_data_opt']),
      tagAccessPassword: json['tag_access_password'] as String? ?? '',
      useSmartZones: json['use_smart_zones'] as bool? ?? false,
      encodingStandard:
          EncodingStandard.fromJson(json['encoding_standard'] as String?),
      customerXcodePrefix:
          int.tryParse(json['customer_xcode_prefix']?.toString() ?? '') ?? 0,
      displayCurrency: _parseDisplayCurrency(json),
    );
  }

  /// Reads the nested `display_currency` object. Falls back to a flat legacy
  /// `currency_symbol` (older serialized/cached payloads), else the ILS default.
  static DisplayCurrency _parseDisplayCurrency(Map<String, dynamic> json) {
    final raw = json['display_currency'];
    if (raw is Map<String, dynamic>) return DisplayCurrency.fromJson(raw);
    final legacySymbol = json['currency_symbol'] as String?;
    if (legacySymbol != null && legacySymbol.isNotEmpty) {
      return DisplayCurrency.ils.copyWith(symbol: legacySymbol);
    }
    return DisplayCurrency.ils;
  }

  Map<String, dynamic> toJson() {
    return {
      'barcode_standards': barcodeStandards,
      'customer_prefixes': customerPrefixes,
      'prefix_length': prefixLength,
      'display_catalog_data': displayCatalogData,
      'display_catalog_data_opt': displayCatalogDataOpt,
      'tag_access_password': tagAccessPassword,
      'use_smart_zones': useSmartZones,
      'encoding_standard': encodingStandard.toJson(),
      'customer_xcode_prefix': customerXcodePrefix.toString(),
      'display_currency': displayCurrency.toJson(),
    };
  }

  GroupSettings copyWith({
    List<String>? barcodeStandards,
    List<String>? customerPrefixes,
    int? prefixLength,
    List<String>? displayCatalogData,
    List<String>? displayCatalogDataOpt,
    String? tagAccessPassword,
    bool? useSmartZones,
    EncodingStandard? encodingStandard,
    int? customerXcodePrefix,
    DisplayCurrency? displayCurrency,
  }) {
    return GroupSettings(
      barcodeStandards: barcodeStandards ?? this.barcodeStandards,
      customerPrefixes: customerPrefixes ?? this.customerPrefixes,
      prefixLength: prefixLength ?? this.prefixLength,
      displayCatalogData: displayCatalogData ?? this.displayCatalogData,
      displayCatalogDataOpt:
          displayCatalogDataOpt ?? this.displayCatalogDataOpt,
      tagAccessPassword: tagAccessPassword ?? this.tagAccessPassword,
      useSmartZones: useSmartZones ?? this.useSmartZones,
      encodingStandard: encodingStandard ?? this.encodingStandard,
      customerXcodePrefix: customerXcodePrefix ?? this.customerXcodePrefix,
      displayCurrency: displayCurrency ?? this.displayCurrency,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GroupSettings &&
        _listEquals(other.barcodeStandards, barcodeStandards) &&
        _listEquals(other.customerPrefixes, customerPrefixes) &&
        other.prefixLength == prefixLength &&
        _listEquals(other.displayCatalogData, displayCatalogData) &&
        _listEquals(other.displayCatalogDataOpt, displayCatalogDataOpt) &&
        other.tagAccessPassword == tagAccessPassword &&
        other.useSmartZones == useSmartZones &&
        other.encodingStandard == encodingStandard &&
        other.customerXcodePrefix == customerXcodePrefix &&
        other.displayCurrency == displayCurrency;
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAll(barcodeStandards),
        Object.hashAll(customerPrefixes),
        prefixLength,
        Object.hashAll(displayCatalogData),
        Object.hashAll(displayCatalogDataOpt),
        tagAccessPassword,
        useSmartZones,
        encodingStandard,
        customerXcodePrefix,
        displayCurrency,
      );

  bool _listEquals<T>(List<T>? a, List<T>? b) {
    if (a == null) return b == null;
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
