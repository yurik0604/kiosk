import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/format/currency.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/info_table.dart';
import '../../../core/widgets/kiosk_sheet.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../session/presentation/product_card.dart' show productFallbackIcon;
import '../data/variant_fields_provider.dart';
import '../domain/catalog_item.dart';
import '../domain/catalog_item_display.dart';
import '../domain/variant_fields.dart';

/// Opens a read-only bottom sheet with everything the catalog holds for
/// [item]: photo, names and price, every identifier (all barcodes, model), the
/// description, every free-form attribute and the catalog bookkeeping.
Future<void> showCatalogItemDetails({
  required BuildContext context,
  required CatalogItem item,
}) {
  return showKioskSheet<void>(
    context: context,
    builder: (_) => CatalogItemDetailsSheet(item: item),
  );
}

class CatalogItemDetailsSheet extends ConsumerWidget {
  const CatalogItemDetailsSheet({super.key, required this.item});

  final CatalogItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final attributeRows = _attributeRows(
      l10n,
      ref.watch(variantFieldsProvider),
    );

    final sections = <Widget>[
      if (item.description.trim().isNotEmpty)
        InfoSection(
          title: l10n.catalogItemDescription,
          child: Text(
            item.description.trim(),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w500,
              height: 1.5,
            ),
          ),
        ),
      InfoSection(
        title: l10n.catalogItemIdentifiers,
        child: InfoTable(rows: _identifierRows(l10n)),
      ),
      if (attributeRows.isNotEmpty)
        InfoSection(
          title: l10n.catalogItemAttributes,
          child: InfoTable(rows: attributeRows),
        ),
      InfoSection(
        title: l10n.catalogTitle,
        child: InfoTable(rows: _catalogRows(l10n, locale)),
      ),
    ];

    return KioskSheetFrame(
      header: _Header(item: item),
      sections: sections,
      closeLabel: l10n.catalogItemClose,
    );
  }

  List<InfoRowData> _identifierRows(AppLocalizations l10n) {
    final extraBarcodes = [
      item.barcode1,
      item.barcode2,
      item.barcode3,
    ].where((b) => b.trim().isNotEmpty).toList();
    return [
      InfoRowData(l10n.catalogItemBarcode, item.barcode, ltr: true),
      for (var i = 0; i < extraBarcodes.length; i++)
        InfoRowData(
          l10n.catalogItemExtraBarcode(i + 2),
          extraBarcodes[i],
          ltr: true,
        ),
      if (item.model.isNotEmpty)
        InfoRowData(l10n.catalogItemModel, item.model, ltr: true),
      if (item.modelName.isNotEmpty)
        InfoRowData(l10n.catalogItemModelName, item.modelName),
    ];
  }

  /// Every non-empty attribute: the known keys first, in a fixed order and
  /// with translated labels, then any other key the server sent, as-is. The
  /// size and colour rows are the item's size and colour as resolved with
  /// [variantFields] (none when it sets no such role); the keys they are read
  /// from get no rows of their own. Without a configured role, a literal
  /// `size` / `color` attribute is an ordinary attribute row.
  List<InfoRowData> _attributeRows(
    AppLocalizations l10n,
    VariantFields variantFields,
  ) {
    final attrs = item.attrs;
    final known = <String, String>{
      'brand': l10n.catalogAttrBrand,
      'category': l10n.catalogAttrCategory,
      'subCategory': l10n.catalogAttrSubCategory,
      'gender': l10n.catalogAttrGender,
      'size': l10n.catalogAttrSize,
      'color': l10n.catalogAttrColor,
      'material': l10n.sectionMaterial,
      'season': l10n.catalogAttrSeason,
      'origin': l10n.sectionOrigin,
      'careInstructions': l10n.sectionCare,
    };
    // colorHex is the color row's swatch; the configured keys are the size and
    // color rows. A literal size / color key is left out only while its role is
    // configured, so it never shows next to the resolved row under its label.
    final hidden = {
      'colorHex',
      ...variantFields.keys,
      if (variantFields.size != null) 'size',
      if (variantFields.color != null) 'color',
    };
    // The roles' rows are resolved, never read from these keys directly.
    const roles = {'size', 'color'};

    final rows = <InfoRowData>[];
    for (final MapEntry(:key, value: label) in known.entries) {
      final value = switch (key) {
        'size' => item.sizeText(variantFields),
        'color' => item.colorText(variantFields),
        _ => attrs[key] ?? '',
      }.trim();
      if (value.isEmpty) continue;
      rows.add(
        InfoRowData(
          label,
          key == 'gender' ? localizedGender(l10n, value) : value,
          swatch: key == 'color'
              ? colorFromHex(item.colorSwatchHex(variantFields))
              : null,
        ),
      );
    }
    final others =
        attrs.entries
            .where(
              (e) =>
                  (!known.containsKey(e.key) || roles.contains(e.key)) &&
                  !hidden.contains(e.key) &&
                  e.value.trim().isNotEmpty,
            )
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    for (final e in others) {
      rows.add(InfoRowData(humanizeAttributeKey(e.key), e.value.trim()));
    }
    return rows;
  }

  List<InfoRowData> _catalogRows(AppLocalizations l10n, String locale) => [
    if (item.catalogId != 0)
      InfoRowData(
        l10n.catalogItemCatalogId,
        item.catalogId.toString(),
        ltr: true,
      ),
    InfoRowData(
      l10n.catalogItemLastUpdated,
      DateFormat(
        'dd MMM yyyy, HH:mm',
        locale,
      ).format(item.lastUpdateDate.toLocal()),
    ),
  ];
}

/// The gender attribute's value in the UI language; unknown values as-is.
String localizedGender(AppLocalizations l10n, String raw) =>
    switch (raw.toLowerCase()) {
      'men' => l10n.genderMen,
      'women' => l10n.genderWomen,
      'unisex' => l10n.genderUnisex,
      _ => raw,
    };

/// A `#RRGGBB` / `RRGGBB` color; null when it isn't one.
Color? colorFromHex(String hex) {
  final cleaned = hex.replaceAll('#', '').trim();
  if (cleaned.length != 6) return null;
  final value = int.tryParse(cleaned, radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

/// A raw attribute key as a readable label: `fabricWeight` / `fabric_weight`
/// → `Fabric weight`. Used for keys the app has no translation for.
String humanizeAttributeKey(String key) {
  final words = key
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'[_\-]+'), ' ')
      .trim()
      .toLowerCase();
  if (words.isEmpty) return key;
  return words[0].toUpperCase() + words.substring(1);
}

class _Header extends StatelessWidget {
  const _Header({required this.item});

  final CatalogItem item;

  static const double _imageSize = 160;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceXS,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
            child: SizedBox.square(
              dimension: _imageSize,
              child: _ItemImage(item: item),
            ),
          ),
          const SizedBox(width: KioskTokens.spaceM),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.modelName.isNotEmpty)
                  Text(
                    item.modelName.toUpperCase(),
                    style: textTheme.labelLarge?.copyWith(
                      color: scheme.secondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 6),
                Text(
                  item.name,
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: KioskTokens.spaceS),
                Currency.amount(
                  fmt.format(item.price),
                  style: textTheme.headlineMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          KioskSheetCloseButton(
            tooltip: AppLocalizations.of(context).catalogItemClose,
          ),
        ],
      ),
    );
  }
}

class _ItemImage extends StatelessWidget {
  const _ItemImage({required this.item});

  final CatalogItem item;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Icon(
        productFallbackIcon(item.category, item.subCategory),
        size: 56,
        color: KioskTokens.imagePlaceholderIcon,
      ),
    );
    return ColoredBox(
      color: KioskTokens.imagePlaceholder,
      child: item.imgUrl.isEmpty
          ? fallback
          : Image.network(
              item.imgUrl,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: KioskTokens.imagePlaceholderIcon.withValues(
                          alpha: 0.4,
                        ),
                      ),
                    ),
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
