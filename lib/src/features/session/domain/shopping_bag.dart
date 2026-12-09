import 'dart:ui' show Locale;

import '../../catalog/domain/catalog_item.dart';
import '../../kiosk/domain/kiosk_catalog_config.dart';

/// A shopping-bag type the shopper can add from the "Need a bag?" picker: a
/// configured [KioskBagConfig] resolved to the [item] that goes into the cart.
///
/// A catalog bag's [item] is the synced catalog item; a kiosk-defined bag's is
/// built from its settings (not stored in the catalog), so either one prices,
/// prints and reports like any other cart line.
class ShoppingBag {
  const ShoppingBag({
    required this.source,
    required this.item,
    this.nameEn = '',
  });

  final KioskBagSource source;
  final CatalogItem item;

  /// A kiosk-defined bag's English name; '' when it has none (always for a
  /// catalog bag, whose name is the catalog's).
  final String nameEn;

  /// The barcode the bag's cart lines carry.
  String get barcode => item.barcode;

  /// The name to show the shopper in [locale]: the English name while the
  /// kiosk speaks English (when one is set), else the bag's own name.
  ///
  /// Display only — the cart line, receipt and ERP keep [item]'s name.
  String displayName(Locale locale) =>
      locale.languageCode == 'en' && nameEn.isNotEmpty ? nameEn : item.name;

  /// Resolves the configured bags, in their configured order.
  ///
  /// A catalog bag whose barcode [findInCatalog] can't find is left out (the
  /// kiosk can't price it) and reported through [onMissing]. A bag that
  /// resolves to a barcode already offered is left out too.
  ///
  /// A kiosk-defined bag without a model gets its barcode as its model: the
  /// sale line's ERP item code is read from the model by default, so the bag
  /// still reaches the ERP under a code the store recognises.
  static List<ShoppingBag> resolve(
    Iterable<KioskBagConfig> configs, {
    required CatalogItem? Function(String barcode) findInCatalog,
    void Function(KioskBagConfig config)? onMissing,
  }) {
    final bags = <ShoppingBag>[];
    final seen = <String>{};
    for (final config in configs) {
      final CatalogItem? item = switch (config.source) {
        KioskBagSource.catalog => findInCatalog(config.barcode),
        KioskBagSource.kiosk => CatalogItem(
          barcode: config.barcode,
          name: config.name,
          description: config.description,
          price: config.price,
          imgUrl: config.imageUrl,
          model: config.model.isEmpty ? config.barcode : config.model,
        ),
      };
      if (item == null) {
        onMissing?.call(config);
        continue;
      }
      if (seen.add(item.barcode)) {
        bags.add(
          ShoppingBag(source: config.source, item: item, nameEn: config.nameEn),
        );
      }
    }
    return List.unmodifiable(bags);
  }
}
