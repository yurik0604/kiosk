import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/currency.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/modal_scale.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/data/variant_fields_provider.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../data/session_controller.dart';
import '../domain/cart_item.dart';
import 'product_details_sheet.dart';

// The card's geometry (heights, widths, padding, gaps, radius) is designed
// for a full-size kiosk and scaled down on compact screens through
// [ModalScale], so a 10" tablet fits more cards. The name and price shrink
// with the theme's title scale; the small labels (model, barcode, chips) keep
// their size so they stay readable.
const double _kCardMinHeight = 144;
const double _kImageWidth = 160;

/// The product name is the card's headline: a step above the theme's
/// headlineMedium (which also sets the price), so it reads first.
const double _kNameScale = 1.15;

/// The final price is what the shopper looks for: scaled above the theme's
/// headlineMedium, so it reads larger than the name.
const double _kPriceScale = 1.3;

/// The barcode is reference detail, kept small so it doesn't compete with the
/// name or price.
const double _kBarcodeFontSize = 13;

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.item, this.onRemove, this.onTap});

  final CartItem item;

  /// Cart action. When null (browse mode), no remove affordance is offered.
  final VoidCallback? onRemove;

  /// Optional tap override. When provided it replaces the default behaviour
  /// (opening the cart details sheet), letting the catalog browse screen reuse
  /// the card without the cart's remove flow.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );
    final p = item.item;
    final s = ModalScale.of(context);
    final radius = BorderRadius.circular(s(KioskTokens.radiusLarge));
    final imageWidth = s(_kImageWidth);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 18,
            spreadRadius: 0,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 4,
            spreadRadius: 0,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: scheme.surface,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            if (onTap != null) {
              onTap!();
            } else if (onRemove != null) {
              showProductDetailsSheet(
                context: context,
                item: item,
                onRemove: onRemove!,
              );
            }
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s(_kCardMinHeight)),
            // The card height is driven by the content Row. The image is
            // painted behind it, filling the leading image column via
            // Positioned — so a tall/portrait photo can't stretch the card
            // (Positioned children contribute no intrinsic size).
            child: Stack(
              // Center the content vertically when it is shorter than the
              // min height, instead of leaving the slack below it.
              alignment: AlignmentDirectional.centerStart,
              children: [
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  start: 0,
                  width: imageWidth,
                  child: _ProductImage(
                    imageUrl: p.imgUrl,
                    category: p.category,
                    subCategory: p.subCategory,
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Spacer reserving the image column's width.
                    SizedBox(width: imageWidth),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: s(KioskTokens.spaceM),
                          vertical: s(KioskTokens.spaceS),
                        ),
                        child: _ProductBody(item: item, fmt: fmt),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductBody extends ConsumerWidget {
  const _ProductBody({required this.item, required this.fmt});
  final CartItem item;
  final CurrencyFormat fmt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final product = item.item;
    final s = ModalScale.of(context);
    final variantFields = ref.watch(variantFieldsProvider);

    final chips = _FadingChipRow(
      children: [
        _InfoChip(
          icon: Icons.straighten_rounded,
          label: product.sizeText(variantFields),
        ),
        _InfoChip(
          icon: Icons.palette_outlined,
          label: product.colorText(variantFields),
          swatchColor: _parseHex(product.colorSwatchHex(variantFields)),
        ),
        if (product.subCategory.isNotEmpty)
          _InfoChip(icon: Icons.category_outlined, label: product.subCategory),
        _InfoChip(
          icon: Icons.person_outline_rounded,
          label: _localizedGender(l10n, product.gender),
        ),
      ],
    );

    final nameStyle = Theme.of(context).textTheme.headlineMedium;
    final barcodeText = product.barcode;
    final barcode = Semantics(
      label: l10n.barcodeLabel(barcodeText),
      child: Row(
        children: [
          Icon(
            Icons.qr_code_2_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              barcodeText,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontSize: _kBarcodeFontSize,
                fontFeatures: const [FontFeature.tabularFigures()],
                letterSpacing: 0.4,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Row 1 — the model (style) code, above the product name. Shown exactly
        // as stored (no case change) and always left-to-right, since it's a
        // code; omitted when the item has none.
        if (product.model.isNotEmpty) ...[
          Text(
            product.model,
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: scheme.secondary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: s(6)),
        ],
        // Row 2 — product name spanning the full width on a single line,
        // cut with an ellipsis when too long.
        Text(
          product.name,
          style: nameStyle?.copyWith(
            fontSize: (nameStyle.fontSize ?? 28) * _kNameScale,
            fontWeight: FontWeight.w600,
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.72),
            height: 1.15,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
        ),
        SizedBox(height: s(KioskTokens.spaceXS)),
        // Row 3 — a 2-column grid whose rows are aligned pairwise with the
        // price column: the attribute chips always sit on the final-price row,
        // and the barcode sits on the discount row (or directly above the
        // chips when there is no discount).
        _DetailsPriceGrid(item: item, fmt: fmt, barcode: barcode, chips: chips),
      ],
    );
  }

  static Color _parseHex(String hex) {
    final cleaned = hex.replaceAll('#', '');
    if (cleaned.length != 6) return Colors.black12;
    return Color(int.parse('FF$cleaned', radix: 16));
  }

  static String _localizedGender(AppLocalizations l10n, String raw) {
    switch (raw.toLowerCase()) {
      case 'men':
        return l10n.genderMen;
      case 'women':
        return l10n.genderWomen;
      case 'unisex':
        return l10n.genderUnisex;
      default:
        return raw;
    }
  }
}

/// Row 3 of the card body: a two-column [Table] that keeps the left column
/// (barcode / chips / discount label) aligned row-for-row with the price
/// column. The price column is [IntrinsicColumnWidth] and end-aligned, so every
/// amount hugs the card's trailing border (decimals line up), matching the
/// totals panel.
///
///   no discount              with discount
///   ┌────────────┬────────┐  ┌──────────────┬────────────┐
///   │ barcode    │        │  │ barcode      │  ₪original  │  (strikethrough)
///   ├────────────┼────────┤  ├──────────────┼────────────┤
///   │ chips      │ ₪final │  │ «label»      │  -₪discount │
///   └────────────┴────────┘  ├──────────────┼────────────┤
///                            │ chips        │  ₪final     │
///                            └──────────────┴────────────┘
///
/// The chips always sit on the final-price row; the barcode pairs with the
/// original price. Only bare amounts live in the price column. The discount
/// *label* sits at the start (image side) of the left column, vertically
/// centered against its value.
class _DetailsPriceGrid extends ConsumerWidget {
  const _DetailsPriceGrid({
    required this.item,
    required this.fmt,
    required this.barcode,
    required this.chips,
  });

  final CartItem item;
  final CurrencyFormat fmt;
  final Widget barcode;
  final Widget chips;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final product = item.item;
    final s = ModalScale.of(context);

    final session = ref.watch(sessionControllerProvider);
    final memberSaves = session.memberSavingsFor(item);
    final effectivePrice = session.effectivePriceFor(item);
    final hasMemberDiscount = memberSaves > 0.005;

    final priceBase = Theme.of(context).textTheme.headlineMedium;
    final priceTextStyle = priceBase?.copyWith(
      fontSize: (priceBase.fontSize ?? 28) * _kPriceScale,
      color: scheme.primary,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: -0.5,
    );
    final discountLabelStyle = Theme.of(context).textTheme.labelMedium
        ?.copyWith(
          color: scheme.error,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          height: 1.0,
        );
    final discountAmountStyle = Theme.of(context).textTheme.titleMedium
        ?.copyWith(color: scheme.error, fontWeight: FontWeight.w700);
    final strikeStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.lineThrough,
    );

    // Discount context, if any. The catalog carries a single price with no
    // sale concept, so the only discount shown is the club-member discount.
    final ({String label, double from, double savings, double to})? discount;
    if (hasMemberDiscount) {
      discount = (
        label: l10n.memberDiscountShort.toUpperCase(),
        from: product.price,
        savings: memberSaves,
        to: effectivePrice,
      );
    } else {
      discount = null;
    }

    // A row of the outer two-column Table. Column 0 is flexible and absorbs all
    // slack, pushing the intrinsic price column flush against the card's trailing
    // border (the far side from the product name — the left edge in RTL): the
    // price block hugs that outer edge.
    TableRow priceRow(
      Widget left,
      Widget right, {
      TableCellVerticalAlignment valign = TableCellVerticalAlignment.bottom,
    }) => TableRow(
      children: [
        TableCell(
          verticalAlignment: valign,
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: s(KioskTokens.spaceS)),
            child: left,
          ),
        ),
        TableCell(verticalAlignment: valign, child: right),
      ],
    );

    // The emphasized final price, left-aligned so its ₪ sits on the card border
    // like the bottom totals panel's total.
    Widget finalPrice(String text) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Currency.amount(text, style: priceTextStyle),
      ),
    );

    // A spacer row that adds vertical breathing room between two price rows.
    TableRow gap(double height) => TableRow(
      children: [
        SizedBox(height: height),
        const SizedBox.shrink(),
      ],
    );

    final List<TableRow> tableRows;
    if (discount != null) {
      // The strike-through original and the discount share one font. Render each
      // with [Currency.decimalAligned]: the whole part (`₪65`, `-₪20`) is right-
      // aligned inside a shared-width slot and the `.00` follows, so both rows'
      // decimal points land on the same vertical axis — dot below dot — no matter
      // how many integer digits each has. The slot width is the widest of the two
      // whole parts, measured with the actual text styles. The big final price is
      // border-anchored on its own row below.
      final originalParts = fmt.formatParts(discount.from);
      final savingsParts = fmt.formatParts(discount.savings, signed: true);
      final wholeSlot = math.max(
        Currency.measureWidth(originalParts.whole, strikeStyle),
        Currency.measureWidth(savingsParts.whole, discountAmountStyle),
      );
      tableRows = [
        priceRow(
          barcode,
          Currency.decimalAligned(
            originalParts,
            style: strikeStyle,
            wholeSlot: wholeSlot,
          ),
        ),
        gap(2),
        priceRow(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              discount.label,
              style: discountLabelStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Currency.decimalAligned(
            savingsParts,
            style: discountAmountStyle,
            wholeSlot: wholeSlot,
          ),
          valign: TableCellVerticalAlignment.middle,
        ),
        gap(s(KioskTokens.spaceS)),
        priceRow(chips, finalPrice(fmt.format(discount.to))),
      ];
    } else {
      tableRows = [
        priceRow(barcode, const SizedBox.shrink()),
        gap(s(KioskTokens.spaceS)),
        priceRow(chips, finalPrice(fmt.format(product.price))),
      ];
    }

    return Table(
      columnWidths: const {0: FlexColumnWidth(), 1: IntrinsicColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.bottom,
      children: tableRows,
    );
  }
}

class _ProductImage extends StatelessWidget {
  const _ProductImage({
    required this.imageUrl,
    required this.category,
    required this.subCategory,
  });

  final String imageUrl;
  final String category;
  final String subCategory;

  @override
  Widget build(BuildContext context) {
    final iconSize = ModalScale.of(context)(48);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: KioskTokens.imagePlaceholder),
        if (imageUrl.isNotEmpty)
          Image.network(
            imageUrl,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: KioskTokens.imagePlaceholderIcon.withValues(
                      alpha: 0.4,
                    ),
                  ),
                ),
              );
            },
            errorBuilder: (_, _, _) => Center(
              child: Icon(
                productFallbackIcon(category, subCategory),
                size: iconSize,
                color: KioskTokens.imagePlaceholderIcon,
              ),
            ),
          )
        else
          Center(
            child: Icon(
              productFallbackIcon(category, subCategory),
              size: iconSize,
              color: KioskTokens.imagePlaceholderIcon,
            ),
          ),
      ],
    );
  }
}

/// A single-line, horizontally scrollable row of attribute chips.
///
/// The chips never wrap (so the card keeps its fixed height) and never paint
/// over the neighbouring price column: the row is hard-clipped to its own box
/// and its trailing edge fades out, signalling "swipe for more" while keeping
/// clear of the price. Trailing padding keeps the last visible chip off the
/// price when the row happens to fit exactly.
class _FadingChipRow extends StatelessWidget {
  const _FadingChipRow({required this.children});

  final List<Widget> children;

  /// Width of the trailing fade, in logical pixels.
  static const double _fadeWidth = 24.0;

  /// Space between two chips, scaled to the screen.
  static double _spacing(BuildContext context) =>
      ModalScale.of(context)(KioskTokens.spaceXS);

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final spacing = _spacing(context);

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: spacing),
          children[i],
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scroller = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.hardEdge,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsetsDirectional.only(end: _fadeWidth),
          child: row,
        );

        // Only fade the trailing edge when the chips actually overflow the
        // available width — otherwise a fully-visible chip (the one nearest the
        // price column) would be needlessly dimmed. A dry layout of the row at
        // unbounded width tells us its intrinsic extent.
        final needsFade =
            constraints.maxWidth.isFinite &&
            _intrinsicRowWidth(context) + _fadeWidth >
                constraints.maxWidth + 0.5;
        if (!needsFade) return scroller;

        return ShaderMask(
          // The mask multiplies the child's alpha, so we only need the alpha
          // channel of these colours to matter — opaque = keep, transparent =
          // fade. The fade sits on the trailing (swipe-from) edge, which is the
          // left in RTL and the right in LTR.
          shaderCallback: (bounds) {
            final fadeStop = bounds.width <= _fadeWidth
                ? 1.0
                : 1.0 - (_fadeWidth / bounds.width);
            return LinearGradient(
              begin: isRtl ? Alignment.centerRight : Alignment.centerLeft,
              end: isRtl ? Alignment.centerLeft : Alignment.centerRight,
              colors: const [Colors.white, Colors.white, Colors.transparent],
              stops: [0.0, fadeStop, 1.0],
            ).createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height));
          },
          blendMode: BlendMode.dstIn,
          child: scroller,
        );
      },
    );
  }

  /// Intrinsic width of the chip row (chips + inter-chip gaps) measured against
  /// the current text scale, without the trailing fade padding.
  double _intrinsicRowWidth(BuildContext context) {
    final spacing = _spacing(context);
    var total = 0.0;
    for (var i = 0; i < children.length; i++) {
      if (i > 0) total += spacing;
      final chip = children[i];
      if (chip is _InfoChip) total += chip.intrinsicWidth(context);
    }
    return total;
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label, this.swatchColor});
  final IconData icon;
  final String label;
  final Color? swatchColor;

  // Layout constants — kept in sync with build() so the row can predict its
  // own extent without a real layout pass.
  static const double _hPadding = 10;
  static const double _vPadding = 4;
  static const double _leadingGap = 6;
  static const double _swatchSize = 12;
  static const double _iconSize = 14;

  /// Predicted laid-out width of this chip at the current text scale. Mirrors
  /// the structure built in [build]: horizontal padding + leading glyph + gap +
  /// text. Used by [_FadingChipRow] to decide whether the row overflows.
  double intrinsicWidth(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 13);
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final leading = swatchColor != null ? _swatchSize : _iconSize;
    return ModalScale.of(context)(_hPadding) * 2 +
        leading +
        _leadingGap +
        painter.width;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = ModalScale.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: s(_hPadding),
        vertical: s(_vPadding),
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outlineVariant, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (swatchColor != null) ...[
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: swatchColor,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant, width: 1),
              ),
            ),
            const SizedBox(width: 6),
          ] else ...[
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

IconData productFallbackIcon(String category, String subCategory) {
  final sub = subCategory.toLowerCase();
  if (sub.contains('jean')) return Icons.checkroom_outlined;
  if (sub.contains('shirt') || sub.contains('tee')) {
    return Icons.dry_cleaning_outlined;
  }
  if (sub.contains('dress')) return Icons.woman_2_outlined;
  if (sub.contains('jacket') || sub.contains('coat')) {
    return Icons.dry_cleaning_outlined;
  }
  if (sub.contains('sneaker') || sub.contains('shoe') || sub.contains('boot')) {
    return Icons.hiking_outlined;
  }
  if (sub.contains('scarf') || sub.contains('hat') || sub.contains('belt')) {
    return Icons.diamond_outlined;
  }
  return switch (category.toLowerCase()) {
    'apparel' => Icons.checkroom_outlined,
    'footwear' => Icons.hiking_outlined,
    'accessories' => Icons.diamond_outlined,
    _ => Icons.shopping_bag_outlined,
  };
}
