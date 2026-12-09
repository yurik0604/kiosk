import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/currency.dart';
import '../../core/format/percent.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/cancel_session_dialog.dart';
import '../../core/widgets/idle_timeout_detector.dart';
import '../../core/widgets/idle_warning_dialog.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../core/logging/app_logger.dart';
import '../detacher/data/detach_controller.dart';
import '../erp/data/erp_catalog_source.dart';
import '../erp/data/erp_providers.dart';
import '../session/data/session_controller.dart';
import '../session/domain/cart_item.dart';
import 'data/deactivation_controller.dart';
import 'data/gift_card_programs_provider.dart';
import 'data/payment_controller.dart';
import 'data/payment_process_controller.dart';
import 'data/payment_terminal_registry.dart';
import 'domain/card_brand.dart';
import 'domain/gift_card_program.dart';
import 'domain/payment_method.dart';
import 'domain/payment_transaction.dart';
import 'presentation/erp_preflight_dialog.dart';
import 'presentation/gift_card_soon_dialog.dart';
import 'presentation/keep_items_dialog.dart';
import 'presentation/payment_logo.dart';
import 'presentation/payment_process_dialog.dart';
import 'presentation/thank_you_dialog.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  /// After this much wall-clock inactivity, the warning dialog is shown.
  static const Duration _idleTimeout = Duration(minutes: 1);

  /// Guard against re-entrant timeouts firing while the warning is already
  /// on screen.
  bool _warningOpen = false;

  @override
  void initState() {
    super.initState();
    // Remind the shopper — once, as the payment screen opens — to keep the
    // items in place until told to (tags are deactivated only after payment).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showKeepItemsDialog(context);
    });
  }

  Future<void> _onIdleTimeout() async {
    if (_warningOpen) return;
    setState(() => _warningOpen = true);
    try {
      final keepShopping = await showIdleWarningDialog(context);
      if (!mounted) return;
      if (!keepShopping) {
        // User didn't respond — abort the checkout entirely and reset.
        ref.read(sessionControllerProvider.notifier).reset();
        context.go(AppRoutes.home);
      }
    } finally {
      if (mounted) setState(() => _warningOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final payment = ref.watch(paymentControllerProvider);
    final paymentStatus = ref.watch(
      paymentProcessControllerProvider.select((s) => s.status),
    );
    // Only offer tenders the store's ERP can record (OTECH: card only), so a
    // shopper can't pay with something that would be rejected after charging.
    final erp = ref.watch(saleSettingsProvider);
    // No card tile without a usable terminal (payment off, unknown vendor).
    final cardAvailable = ref.watch(cardPaymentAvailableProvider);
    // Gift cards are offered per program, as switched on in the dashboard. The
    // tiles only say redemption is coming soon (nothing is charged), so they
    // need no tender: gate them on `gift_card` once redemption is real.
    final giftCards = ref.watch(giftCardProgramsProvider);
    final cardOffered =
        cardAvailable && erp.supportsTender(PaymentMethod.creditCard.txnMethod);
    final options = <_PaymentOption>[
      if (cardOffered) const _CardOption(),
      for (final program in giftCards) _GiftCardOption(program),
    ];
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    // Same symbol-first, always-LTR money format as the cart (₪1,115.00).
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );

    final remaining = (session.total - payment.allocated).clamp(
      0.0,
      double.infinity,
    );

    // Pause the idle timer while a transaction is actively running on the
    // terminal — we don't want to pop the user out mid-PIN-entry.
    final isPaymentInFlight =
        paymentStatus != PaymentTransactionStatus.idle &&
        paymentStatus != PaymentTransactionStatus.completed;

    // Never auto-reset while tags are being (or failed to be) deactivated. This
    // is a critical state: the items are paid-for but still alarm-active, so the
    // shopper must resolve it (retry / hand to staff) and leave manually — an
    // "are you there?" timeout must not wipe the session out from under them.
    // Same while paid tags are still being detached.
    final holdItems =
        ref.watch(deactivationControllerProvider.select((s) => s.holdItems)) ||
        ref.watch(detachControllerProvider.select((s) => s.holdItems));

    return PopScope(
      canPop: false,
      child: IdleTimeoutDetector(
        enabled: !_warningOpen && !isPaymentInFlight && !holdItems,
        timeout: _idleTimeout,
        onTimeout: _onIdleTimeout,
        child: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(KioskTokens.spaceL),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Header(l10n: l10n),
                  const SizedBox(height: KioskTokens.spaceL),
                  _TotalsCard(
                    total: session.total,
                    subtotal: session.subtotalBeforeMemberDiscount,
                    discountPct: session.memberDiscountPct,
                    allocated: payment.allocated,
                    remaining: remaining,
                    items: session.items,
                    itemCount: session.itemCount,
                    fmt: fmt,
                  ),
                  const SizedBox(height: KioskTokens.spaceXXL),
                  Text(
                    l10n.paymentSelectMethods,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: KioskTokens.spaceM),
                  Expanded(
                    // Without the card there is nothing to pay with yet.
                    child: !cardOffered
                        ? _PaymentUnavailable(l10n: l10n)
                        : GridView.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  // Up to three methods per row; with fewer,
                                  // each card is wider and its content grows
                                  // with it.
                                  crossAxisCount: options.length.clamp(2, 3),
                                  mainAxisSpacing: KioskTokens.spaceM,
                                  crossAxisSpacing: KioskTokens.spaceM,
                                  childAspectRatio: 1.05,
                                ),
                            itemCount: options.length,
                            itemBuilder: (_, index) {
                              final option = options[index];
                              return _PaymentMethodTile(
                                option: option,
                                amount: switch (option) {
                                  _CardOption() => payment.amountFor(
                                    PaymentMethod.creditCard,
                                  ),
                                  _GiftCardOption() => 0,
                                },
                                total: session.total,
                                fmt: fmt,
                                l10n: l10n,
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: KioskTokens.spaceM),
                  _Footer(l10n: l10n),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        IconButton(
          onPressed: () => context.go(AppRoutes.session),
          icon: const Icon(Icons.arrow_back_rounded, size: 32),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Text(
          l10n.checkoutTitle,
          style: Theme.of(context).textTheme.displayMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
            height: 1.0,
          ),
        ),
      ],
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({
    required this.total,
    required this.subtotal,
    required this.discountPct,
    required this.allocated,
    required this.remaining,
    required this.items,
    required this.itemCount,
    required this.fmt,
  });

  final double total;

  /// Price before the member discount; shown struck through above [total]
  /// when a discount applies.
  final double subtotal;

  /// Member discount percentage, for the discount line's label.
  final double discountPct;
  final double allocated;
  final double remaining;
  final List<CartItem> items;
  final int itemCount;
  final CurrencyFormat fmt;

  static const int _maxThumbs = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final progress = total <= 0 ? 0.0 : (allocated / total).clamp(0.0, 1.0);
    final fullyPaid = remaining < 0.005 && total > 0;
    final hasAllocation = allocated > 0.005;
    final hasDiscount = subtotal - total > 0.005;
    final textTheme = Theme.of(context).textTheme;

    final onCard = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final divider = scheme.outlineVariant;

    return Container(
      padding: const EdgeInsets.all(KioskTokens.spaceXL),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.06),
            blurRadius: 1,
            offset: const Offset(0, 1),
          ),
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.14),
            blurRadius: 28,
            spreadRadius: -6,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Receipt layout, border to border: with a member discount, the
          // original price and the discount as small labelled lines; then the
          // "Total to pay" title and the big final price on one row. Labels
          // and title share the start border, amounts the end border. The item
          // count lives in the cart preview below.
          if (hasDiscount) ...[
            _PriceLine(
              label: l10n.subtotal,
              amount: fmt.format(subtotal),
              color: muted,
              strikethrough: true,
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            _PriceLine(
              label: l10n.memberDiscountLineLabel(formatPercent(discountPct)),
              amount: fmt.format(subtotal - total, signed: true),
              color: scheme.error,
            ),
            const SizedBox(height: KioskTokens.spaceS),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  l10n.totalToPay,
                  style: textTheme.displayMedium?.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w900,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: KioskTokens.spaceM),
              // Shrinks rather than overflows for very large totals.
              Flexible(
                flex: 2,
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Currency.amount(
                      fmt.format(total),
                      style: textTheme.displayLarge?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: KioskTokens.spaceL),
            Container(height: 1, color: divider),
            const SizedBox(height: KioskTokens.spaceM),
            _CartPreview(
              items: items,
              itemCount: itemCount,
              maxThumbs: _maxThumbs,
              onCard: onCard,
              muted: muted,
            ),
          ],
          if (hasAllocation) ...[
            const SizedBox(height: KioskTokens.spaceL),
            Container(height: 1, color: divider),
            const SizedBox(height: KioskTokens.spaceM),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.paymentAllocated.toUpperCase(),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: muted,
                          letterSpacing: 1.2,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Currency.amount(
                        fmt.format(allocated),
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              color: onCard,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      (fullyPaid
                              ? l10n.paymentAllocated
                              : l10n.paymentRemaining)
                          .toUpperCase(),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: muted,
                        letterSpacing: 1.2,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Currency.amount(
                      fmt.format(fullyPaid ? allocated : remaining),
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            color: fullyPaid ? scheme.tertiary : onCard,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: KioskTokens.spaceM),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: scheme.outlineVariant,
                valueColor: AlwaysStoppedAnimation<Color>(
                  fullyPaid ? scheme.tertiary : scheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One small labelled price line on the payment card: the label at the start
/// border (in line with the "Total to pay" title), the amount at the end
/// border.
class _PriceLine extends StatelessWidget {
  const _PriceLine({
    required this.label,
    required this.amount,
    required this.color,
    this.strikethrough = false,
  });

  final String label;
  final String amount;
  final Color color;
  final bool strikethrough;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // Border to border: the label at the start border, in line with the
    // "Total to pay" title below it; the amount at the end border.
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: KioskTokens.spaceM),
        Currency.amount(
          amount,
          style: textTheme.titleLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            decoration: strikethrough ? TextDecoration.lineThrough : null,
          ),
        ),
      ],
    );
  }
}

class _CartPreview extends StatelessWidget {
  const _CartPreview({
    required this.items,
    required this.itemCount,
    required this.maxThumbs,
    required this.onCard,
    required this.muted,
  });

  final List<CartItem> items;
  final int itemCount;
  final int maxThumbs;
  final Color onCard;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(maxThumbs).toList();
    final overflow = items.length - shown.length;
    const thumbSize = 56.0;
    const overlap = 14.0;
    final stackWidth =
        thumbSize +
        (shown.length - 1).clamp(0, maxThumbs) * (thumbSize - overlap);

    return Row(
      children: [
        // The item count at the start border: the number, big, with a small
        // "pcs" suffix on the same baseline.
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '$itemCount',
              maxLines: 1,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                color: onCard,
                fontWeight: FontWeight.w800,
                height: 1.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: KioskTokens.spaceXS),
            Text(
              AppLocalizations.of(context).piecesSuffix,
              maxLines: 1,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(width: KioskTokens.spaceM),
        // The thumbnails take the remaining room, pushed to the end border.
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SizedBox(
              width: stackWidth + (overflow > 0 ? thumbSize - overlap : 0),
              height: thumbSize,
              child: Stack(
                children: [
                  for (var i = 0; i < shown.length; i++)
                    PositionedDirectional(
                      start: i * (thumbSize - overlap),
                      child: _Thumb(item: shown[i], size: thumbSize),
                    ),
                  if (overflow > 0)
                    PositionedDirectional(
                      start: shown.length * (thumbSize - overlap),
                      child: Container(
                        width: thumbSize,
                        height: thumbSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.10),
                          border: Border.all(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHigh,
                            width: 2,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '+$overflow',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A cart-preview thumbnail: the product photo, or — when there is none or it
/// fails to load — the same grey placeholder tile the cart uses, with a camera
/// icon.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.item, required this.size});

  final CartItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final imageUrl = item.item.imgUrl;
    final placeholder = Center(
      child: Icon(
        Icons.photo_camera_rounded,
        size: size * 0.45,
        color: KioskTokens.imagePlaceholderIcon,
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size / 4),
        color: KioskTokens.imagePlaceholder,
      ),
      clipBehavior: Clip.antiAlias,
      child: imageUrl.isEmpty
          ? placeholder
          : Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : const SizedBox.shrink(),
            ),
    );
  }
}

/// A tile on the payment screen: the card terminal, or a gift-card program
/// (shown only — redemption isn't implemented yet).
sealed class _PaymentOption {
  const _PaymentOption();
}

final class _CardOption extends _PaymentOption {
  const _CardOption();
}

final class _GiftCardOption extends _PaymentOption {
  const _GiftCardOption(this.program);

  final GiftCardProgram program;
}

class _PaymentMethodTile extends ConsumerWidget {
  const _PaymentMethodTile({
    required this.option,
    required this.amount,
    required this.total,
    required this.fmt,
    required this.l10n,
  });

  final _PaymentOption option;
  final double amount;
  final double total;
  final CurrencyFormat fmt;
  final AppLocalizations l10n;

  static const double _subtitleLineHeight = 1.3;

  /// Content sizes as a share of the card's width, so the card's content
  /// follows the card: bigger when two cards share a row, smaller with three,
  /// and proportional to the screen either way. Clamped so text stays readable
  /// on a narrow card and doesn't balloon on a wide one.
  static double _iconSizeFor(double w) => (w * 0.30).clamp(56.0, 160.0);
  static double _titleSizeFor(double w) => (w * 0.085).clamp(16.0, 44.0);
  static double _subtitleSizeFor(double w) => (w * 0.048).clamp(13.0, 22.0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          _buildCard(context, ref, constraints.maxWidth),
    );
  }

  Widget _buildCard(BuildContext context, WidgetRef ref, double width) {
    final scheme = Theme.of(context).colorScheme;
    // Every card's logo area has the same size, so titles line up.
    final logoWidth = width * 0.72;
    final logoHeight = _iconSizeFor(width) * 1.15;
    final subtitleFontSize = _subtitleSizeFor(width);
    final spacing = width * 0.04;
    // Reserve two subtitle lines so single-line subtitles occupy the same
    // space and titles stay aligned across cards.
    final subtitleHeight = subtitleFontSize * _subtitleLineHeight * 2 + 2;
    final isActive = amount > 0.005;
    final canStartPayment = total > 0.005;

    final borderRadius = BorderRadius.circular(
      math.min(KioskTokens.radiusLarge, width * 0.08),
    );

    final cardColor = isActive ? scheme.primary : Colors.white;
    final titleColor = isActive
        ? scheme.onPrimary
        : scheme.onSurface.withValues(alpha: 0.72);
    final subtitleColor = isActive
        ? scheme.onPrimary.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;

    return AnimatedContainer(
      duration: KioskTokens.motionFast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: borderRadius,
        boxShadow: [
          if (isActive)
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.38),
              blurRadius: 36,
              spreadRadius: -2,
              offset: const Offset(0, 14),
            )
          else ...[
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.08),
              blurRadius: 1,
              offset: const Offset(0, 1),
            ),
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.16),
              blurRadius: 24,
              spreadRadius: -4,
              offset: const Offset(0, 14),
            ),
          ],
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: borderRadius,
        child: InkWell(
          borderRadius: borderRadius,
          onTap: canStartPayment
              ? () => switch (option) {
                  _CardOption() => runPaymentFlow(
                    context: context,
                    ref: ref,
                    method: PaymentMethod.creditCard,
                    total: total,
                  ),
                  _GiftCardOption(:final program) => showGiftCardSoonDialog(
                    context,
                    program: program,
                  ),
                }
              : null,
          child: Padding(
            padding: EdgeInsets.all(spacing),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // The brands the card stands for, so they read from a step
                // back: the accepted card brands, or the gift card's own logo.
                switch (option) {
                  _CardOption() => _CardBrandGrid(
                    width: logoWidth,
                    height: logoHeight,
                  ),
                  _GiftCardOption(:final program) => PaymentLogo(
                    asset: program.logoAsset,
                    semanticLabel: program.brandName,
                    width: logoWidth,
                    height: logoHeight,
                  ),
                },
                SizedBox(height: spacing),
                Text(
                  switch (option) {
                    _CardOption() => PaymentMethod.creditCard.label(l10n),
                    _GiftCardOption(:final program) => program.brandName,
                  },
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                    letterSpacing: -0.4,
                    fontSize: _titleSizeFor(width),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: subtitleHeight,
                  child: Text(
                    switch (option) {
                      _ when isActive => fmt.format(amount),
                      _CardOption() => PaymentMethod.creditCard.subtitle(l10n),
                      _GiftCardOption() => l10n.paymentMethodGiftCard,
                    },
                    // A money amount stays LTR so RTL can't move its ₪.
                    textDirection: isActive ? TextDirection.ltr : null,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: subtitleColor,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                      fontSize: subtitleFontSize,
                      height: _subtitleLineHeight,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The accepted card brands' logos as the credit card's main image: a 2×2
/// grid of white badges filling [width] × [height], each logo contained in its
/// badge so the wide ones (Isracard) and the square ones (Amex) sit evenly.
class _CardBrandGrid extends StatelessWidget {
  const _CardBrandGrid({required this.width, required this.height});

  final double width;
  final double height;

  static const int _columns = 2;

  @override
  Widget build(BuildContext context) {
    final border = Theme.of(context).colorScheme.outlineVariant;
    final gap = height * 0.08;
    const brands = CardBrand.values;
    final rows = (brands.length / _columns).ceil();
    final badgeWidth = (width - gap * (_columns - 1)) / _columns;
    final badgeHeight = (height - gap * (rows - 1)) / rows;
    final padH = badgeWidth * 0.12;
    final padV = badgeHeight * 0.2;

    Widget badge(CardBrand brand) => Container(
      width: badgeWidth,
      height: badgeHeight,
      padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(badgeHeight * 0.2),
        border: Border.all(color: border),
      ),
      child: PaymentLogo(
        asset: brand.logoAsset,
        semanticLabel: brand.brandName,
        width: badgeWidth - padH * 2,
        height: badgeHeight - padV * 2,
      ),
    );

    return SizedBox(
      width: width,
      height: height,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var row = 0; row < rows; row++)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (
                  var i = row * _columns;
                  i < math.min((row + 1) * _columns, brands.length);
                  i++
                ) ...[
                  if (i > row * _columns) SizedBox(width: gap),
                  badge(brands[i]),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
            ),
            onPressed: () => _confirmCancel(context, ref),
            child: Text(l10n.cancel.toUpperCase()),
          ),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Expanded(
          flex: 2,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
            ),
            onPressed: () {
              ref.read(paymentControllerProvider.notifier).reset();
              context.go(AppRoutes.session);
            },
            child: Text(l10n.back.toUpperCase()),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmCancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showCancelSessionDialog(context);
    if (confirmed && context.mounted) {
      ref.read(paymentControllerProvider.notifier).reset();
      ref.read(sessionControllerProvider.notifier).reset();
      context.go(AppRoutes.home);
    }
  }
}

Future<void> runPaymentFlow({
  required BuildContext context,
  required WidgetRef ref,
  required PaymentMethod method,
  required double total,
}) async {
  if (total <= 0.005) return;

  // ERP pre-flight, BEFORE the card is charged: every line must map to ERP
  // item / color / size codes from the local catalog, or the paid sale could
  // be rejected by the ERP. On failure, stop and send the shopper to staff.
  final erp = ref.read(saleSettingsProvider);
  if (erp.erp) {
    final issues = erp.preflight(
      ref
          .read(sessionControllerProvider)
          .items
          .map((c) => c.item.toErpSource()),
    );
    if (issues.isNotEmpty) {
      AppLogger.instance.w(
        'ERP pre-flight blocked payment: ${issues.join('; ')}',
      );
      await showErpPreflightDialog(context, issues: issues);
      return;
    }
  }

  HapticFeedback.mediumImpact();
  // Capture notifiers + navigation handles BEFORE the await. The `context` we
  // were handed comes from the payment-tile widget, which is rebuilt/deactivated
  // during the sale — so it is NOT safe to use after the dialog closes. The
  // GoRouter and the root NavigatorState, by contrast, are tied to the app
  // shell and survive, so use them for the post-sale thank-you + home nav.
  final paymentProcess = ref.read(paymentProcessControllerProvider.notifier);
  final deactivation = ref.read(deactivationControllerProvider.notifier);
  final detach = ref.read(detachControllerProvider.notifier);
  final session = ref.read(sessionControllerProvider.notifier);
  final router = GoRouter.of(context);
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final success = await showPaymentProcessDialog(
    context: context,
    amount: total,
    method: method,
  );
  paymentProcess.reset();
  // After a detach step the items are already out of the basket — the
  // thank-you must not tell the shopper to take them out now.
  final itemsDetached = detach.itemsTakenToDetacher;
  // Clear the tag-deactivation and detach state so the next sale starts fresh.
  deactivation.reset();
  detach.reset();

  // On a successful sale (payment done + tags deactivated + detached), thank the shopper
  // and return to home for the next customer. The thank-you dialog auto-closes.
  if (!success) return;
  final navContext = rootNavigator.context;
  if (!navContext.mounted) return;
  await showThankYouDialog(context: navContext, showTakeItems: !itemsDetached);
  session.reset();
  // The router is app-shell-scoped (not a widget BuildContext), so it's safe to
  // use across the await above; navigate home for the next customer.
  router.go(AppRoutes.home);
}

/// Shown instead of the tender grid when no tender can be offered (e.g. the
/// store's ERP takes card only and this kiosk has no usable terminal).
class _PaymentUnavailable extends StatelessWidget {
  const _PaymentUnavailable({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.support_agent_rounded, size: 96, color: scheme.primary),
          const SizedBox(height: KioskTokens.spaceM),
          Text(
            l10n.paymentUnavailableTitle,
            textAlign: TextAlign.center,
            style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: KioskTokens.spaceS),
          Text(
            l10n.paymentUnavailableBody,
            textAlign: TextAlign.center,
            style: text.titleLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
