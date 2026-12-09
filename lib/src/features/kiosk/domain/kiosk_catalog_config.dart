import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

/// Where a shopping bag's data (name, description, price, image) comes from.
enum KioskBagSource {
  /// The bag is an item of the group's catalog: only its barcode is configured
  /// and the kiosk shows the synced catalog item.
  catalog,

  /// The bag isn't in the catalog: its data is defined in the kiosk's settings.
  kiosk;

  static KioskBagSource? tryParse(Object? raw) => switch (raw) {
    'catalog' => KioskBagSource.catalog,
    'kiosk' => KioskBagSource.kiosk,
    _ => null,
  };
}

/// One shopping-bag type offered on the kiosk (`catalog_config.bags.items[]`).
///
/// A [KioskBagSource.catalog] bag carries only [barcode]; a
/// [KioskBagSource.kiosk] bag carries its own [name], [description], [price],
/// [imageUrl] and [model] (the sale line's model, from which the ERP item code
/// is read like a catalog item's), plus an optional English name [nameEn]
/// shown instead of [name] while the kiosk speaks English.
class KioskBagConfig {
  const KioskBagConfig({
    required this.source,
    required this.barcode,
    this.name = '',
    this.nameEn = '',
    this.description = '',
    this.price = 0,
    this.imageUrl = '',
    this.model = '',
  });

  const KioskBagConfig.catalog(this.barcode)
    : source = KioskBagSource.catalog,
      name = '',
      nameEn = '',
      description = '',
      price = 0,
      imageUrl = '',
      model = '';

  final KioskBagSource source;
  final String barcode;
  final String name;

  /// The English name; '' when only [name] is set.
  final String nameEn;
  final String description;
  final double price;
  final String imageUrl;
  final String model;

  /// Parses one entry; null when it can't describe a bag the kiosk can sell
  /// (unknown source, no barcode, a kiosk bag without a name or price).
  static KioskBagConfig? tryParse(Object? json) {
    if (json is! Map) return null;
    final source = KioskBagSource.tryParse(json['source']);
    final barcode = _string(json['barcode']);
    if (source == null || barcode.isEmpty) return null;
    if (source == KioskBagSource.catalog) {
      return KioskBagConfig.catalog(barcode);
    }

    final name = _string(json['name']);
    final price = json['price'];
    if (name.isEmpty || price is! num || price.isNegative) return null;
    return KioskBagConfig(
      source: source,
      barcode: barcode,
      name: name,
      nameEn: _string(json['name_en']),
      description: _string(json['description']),
      price: price.toDouble(),
      imageUrl: _string(json['image_url']),
      model: _string(json['model']),
    );
  }

  Map<String, dynamic> toJson() => switch (source) {
    KioskBagSource.catalog => {'source': source.name, 'barcode': barcode},
    KioskBagSource.kiosk => {
      'source': source.name,
      'barcode': barcode,
      'name': name,
      'name_en': nameEn,
      'description': description,
      'price': price,
      'image_url': imageUrl,
      'model': model,
    },
  };

  static String _string(Object? v) => v is String ? v.trim() : '';

  @override
  bool operator ==(Object other) =>
      other is KioskBagConfig &&
      other.source == source &&
      other.barcode == barcode &&
      other.name == name &&
      other.nameEn == nameEn &&
      other.description == description &&
      other.price == price &&
      other.imageUrl == imageUrl &&
      other.model == model;

  @override
  int get hashCode => Object.hash(
    source,
    barcode,
    name,
    nameEn,
    description,
    price,
    imageUrl,
    model,
  );

  @override
  String toString() => 'KioskBagConfig{${source.name}: $barcode}';
}

/// The shopping bags the kiosk offers (`catalog_config.bags`).
class KioskBagsConfig {
  const KioskBagsConfig({this.enabled = false, this.items = const []});

  static const KioskBagsConfig none = KioskBagsConfig();

  /// Whether shoppers are offered bags at all. The [items] are kept while off
  /// so the dashboard can switch them back on.
  final bool enabled;

  /// The bag types, in the order the kiosk shows them.
  final List<KioskBagConfig> items;

  /// The bag types shoppers are offered: none while switched off.
  List<KioskBagConfig> get offered => enabled ? items : const [];

  factory KioskBagsConfig.fromJson(Object? json) {
    if (json is! Map) return none;
    final rawItems = json['items'];
    return KioskBagsConfig(
      enabled: json['enabled'] == true,
      items: rawItems is List
          ? rawItems
                .map(KioskBagConfig.tryParse)
                .whereType<KioskBagConfig>()
                .toList(growable: false)
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'items': [for (final item in items) item.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is KioskBagsConfig &&
      other.enabled == enabled &&
      listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(enabled, Object.hashAll(items));
}

/// The kiosk's catalog settings (`catalog_config`).
///
/// Only [bags] has a schema; the rest of the blob is kept verbatim in [raw] so
/// caching the kiosk and reading it back loses nothing the backend sent.
///
/// ```json
/// {
///   "bags": {
///     "enabled": true,
///     "items": [
///       {"source": "catalog", "barcode": "7290012345678"},
///       {"source": "kiosk", "barcode": "BAG-L", "name": "Large paper bag",
///        "description": "", "price": 0.5, "image_url": "", "model": ""}
///     ]
///   }
/// }
/// ```
class KioskCatalogConfig {
  const KioskCatalogConfig({
    this.bags = KioskBagsConfig.none,
    this.raw = const {},
  });

  final KioskBagsConfig bags;

  /// The `catalog_config` object as the backend sent it.
  final Map<String, dynamic> raw;

  factory KioskCatalogConfig.fromJson(Map<String, dynamic> json) =>
      KioskCatalogConfig(
        bags: KioskBagsConfig.fromJson(json['bags']),
        raw: json,
      );

  Map<String, dynamic> toJson() => raw;

  @override
  bool operator ==(Object other) =>
      other is KioskCatalogConfig &&
      other.bags == bags &&
      jsonEncode(other.raw) == jsonEncode(raw);

  @override
  int get hashCode => Object.hash(bags, jsonEncode(raw));
}
