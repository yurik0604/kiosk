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
import '../data/shopping_bags_provider.dart';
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

    // Two columns: the product details on the image side, and a price column
    // against the card's trailing border. The price column spans the card's
    // full height, so a discount (original + discount + final, stacked) fits
    // beside the details instead of adding a row — a discounted card is
    // exactly as tall as a full-price one.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The model (style) code, above the product name. Shown exactly
              // as stored (no case change) and always left-to-right, since
              // it's a code; omitted when the item has none.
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
              // Product name on a single line, cut with an ellipsis when too
              // long.
              Text(
                cartItemDisplayName(context, ref, item),
                style: nameStyle?.copyWith(
                  fontSize: (nameStyle.fontSize ?? 28) * _kNameScale,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface.withValues(alpha: 0.72),
                  height: 1.15,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
              ),
              SizedBox(height: s(KioskTokens.spaceXS)),
              barcode,
              SizedBox(height: s(KioskTokens.spaceS)),
              // The chips sit on the card's bottom line, level with the final
              // price.
              chips,
            ],
          ),
        ),
        SizedBox(width: s(KioskTokens.spaceS)),
        _PriceColumn(item: item, fmt: fmt),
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

/// The card's price column, hugging the trailing border (the far side from
/// the product name — the left edge in RTL), bottom-aligned with the chips.
///
///   no discount        with discount
///                      ┌──────────────────────┐
///                      │            ₪original │  (small, muted, struck)
///                      │ «label»  -₪discount  │  (small, soft red)
///   ┌────────┐         │                      │
///   │ ₪final │         │ ₪final               │
///   └────────┘         └──────────────────────┘
///
/// The original and the discount are quiet secondary lines — light weight,
/// small, no background — so the final price stays the one bold figure. The
/// struck original and the discount amount share one font and are rendered
/// with [Currency.decimalAligned] against a shared whole-part slot, so their
/// decimal points line up — dot below dot.
class _PriceColumn extends ConsumerWidget {
  const _PriceColumn({required this.item, required this.fmt});

  final CartItem item;
  final CurrencyFormat fmt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final s = ModalScale.of(context);

    final session = ref.watch(sessionControllerProvider);
    final memberSaves = session.memberSavingsFor(item);
    final hasMemberDiscount = memberSaves > 0.005;
    final finalAmount = hasMemberDiscount
        ? session.effectivePriceFor(item)
        : item.item.price;

    final priceBase = theme.textTheme.headlineMedium;
    final finalStyle = priceBase?.copyWith(
      fontSize: (priceBase.fontSize ?? 28) * _kPriceScale,
      color: scheme.primary,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: -0.5,
    );
    final finalPrice = Currency.amount(
      fmt.format(finalAmount),
      style: finalStyle,
    );

    // The catalog carries a single price with no sale concept, so the only
    // discount shown is the club-member discount.
    if (!hasMemberDiscount) return finalPrice;

    // Secondary lines: small and light, so they don't compete with the final
    // price. The struck original is muted; the discount a softened red.
    final muted = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    final discountColor = Color.lerp(
      scheme.error,
      scheme.onSurfaceVariant,
      0.2,
    );
    final strikeStyle = theme.textTheme.titleMedium?.copyWith(
      color: muted,
      fontWeight: FontWeight.w400,
      decoration: TextDecoration.lineThrough,
      decorationColor: muted,
      height: 1.2,
    );
    final discountAmountStyle = theme.textTheme.titleMedium?.copyWith(
      color: discountColor,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    // The label in the amount's own size (one line, one size), lighter.
    final discountLabelStyle = discountAmountStyle?.copyWith(
      fontWeight: FontWeight.w500,
    );

    final originalParts = fmt.formatParts(item.item.price);
    final savingsParts = fmt.formatParts(memberSaves, signed: true);
    final wholeSlot = math.max(
      Currency.measureWidth(originalParts.whole, strikeStyle),
      Currency.measureWidth(savingsParts.whole, discountAmountStyle),
    );
    // Each line sits on a baseline a whole number of physical pixels from the
    // column's top (see [_PixelLine]): the list scrolls by fractional pixels
    // and the renderer snaps every text run to the pixel grid on its own, so
    // lines at fractional distances would round apart and visibly jiggle
    // against each other while scrolling.
    final px = _PixelLine.snapper(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _PixelLine(
          style: strikeStyle,
          child: Currency.decimalAligned(
            originalParts,
            style: strikeStyle,
            wholeSlot: wholeSlot,
          ),
        ),
        _PixelLine(
          style: discountAmountStyle,
          // One baseline for the label and its amount (two font sizes), so
          // they round together and the gap between them never jumps.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                l10n.memberDiscountShort,
                style: discountLabelStyle,
                maxLines: 1,
                softWrap: false,
              ),
              SizedBox(width: s(6)),
              Currency.decimalAligned(
                savingsParts,
                style: discountAmountStyle,
                wholeSlot: wholeSlot,
              ),
            ],
          ),
        ),
        SizedBox(height: px(s(KioskTokens.spaceXS))),
        _PixelLine(style: finalStyle, child: finalPrice),
      ],
    );
  }
}

/// One line of text placed so its baseline, and its height, are whole numbers
/// of physical pixels: stacked [_PixelLine]s then keep exact pixel distances
/// between their baselines however the list's fractional scroll offset makes
/// the renderer round them. The line takes the height [style] gives a line of
/// text (font size × line height), with the baseline where the text style
/// would put it.
class _PixelLine extends StatelessWidget {
  const _PixelLine({required this.style, required this.child});

  final TextStyle? style;
  final Widget child;

  /// The app font's ascent share of a line (Rubik: ascent 0.935 / (ascent
  /// 0.935 + descent 0.25)), so the baseline lands where [Text] puts it.
  static const double _ascentShare = 0.79;

  /// Rounds a logical length to whole physical pixels on this screen.
  static double Function(double) snapper(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return (value) => (value * dpr).roundToDouble() / dpr;
  }

  @override
  Widget build(BuildContext context) {
    final px = snapper(context);
    final fontSize = MediaQuery.textScalerOf(
      context,
    ).scale(style?.fontSize ?? 14);
    final lineHeight = fontSize * (style?.height ?? 1.2);
    return SizedBox(
      height: px(lineHeight),
      child: Baseline(
        baseline: px(lineHeight * _ascentShare),
        baselineType: TextBaseline.alphabetic,
        child: child,
      ),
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
