import 'catalog_item.dart';
import 'variant_fields.dart';

/// UI-facing accessors for the descriptive fields that used to be first-class
/// columns on the old `Product` entity and now live in [CatalogItem.attrs].
///
/// Centralizing the attribute key names here means there is a single place to
/// adjust them once the server's `attrs` shape is confirmed. Every accessor
/// degrades to an empty string when the attribute is absent, so the UI can gate
/// on `isEmpty` exactly as it did before.
///
/// An item's size and colour depend on the group's catalog ([VariantFields],
/// `variantFieldsProvider`), so they take it: [sizeText], [colorText],
/// [variantLabel], [colorSwatchHex].
extension CatalogItemDisplay on CatalogItem {
  String get brand => attr('brand');
  String get category => attr('category');
  String get subCategory => attr('subCategory');
  String get gender => attr('gender');
  String get colorHex => attr('colorHex');
  String get material => attr('material');
  String get careInstructions => attr('careInstructions');
  String get origin => attr('origin');
  String get season => attr('season');

  /// The size as shown: from the keys [fields] sets for it (its name, only
  /// its number when a number leads it — `42 EU` → `42` —, else its code). Empty when [fields] sets none: no other key is guessed.
  String sizeText(VariantFields fields) => fields.size?.sizeTextOf(attr) ?? '';

  /// The colour as shown: from the keys [fields] sets for it (its name, a
  /// leading code dropped, else its code). Empty when [fields] sets none: no
  /// other key is guessed.
  String colorText(VariantFields fields) =>
      fields.color?.colorTextOf(attr) ?? '';

  /// The colour swatch as shown (`#rrggbb`, else empty): the colour role's
  /// table entry ([VariantField.swatchOf]: by code, else by name), else the
  /// item's own `colorHex`.
  String colorSwatchHex(VariantFields fields) =>
      fields.color?.swatchOf(attr) ?? colorHex;

  /// Size and colour on one line (`M · Black`), the empty ones left out.
  String variantLabel(VariantFields fields) => [
    sizeText(fields),
    colorText(fields),
  ].where((part) => part.isNotEmpty).join(' · ');
}
