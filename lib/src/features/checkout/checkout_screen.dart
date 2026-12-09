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
import '../session/presentation/product_card.dart';
import 'data/card_brands_provider.dart';
import 'data/deactivation_controller.dart';
import 'data/gift_card_programs_provider.dart';
import 'data/installment_policy_provider.dart';
import 'data/payment_controller.dart';
import 'data/payment_process_controller.dart';
import 'data/payment_terminal_registry.dart';
import 'domain/card_brand.dart';
import 'domain/gift_card_program.dart';
import 'domain/payment_method.dart';
import 'domain/payment_plan.dart';
import 'domain/payment_transaction.dart';
import 'presentation/erp_preflight_dialog.dart';
import 'presentation/gift_card_soon_dialog.dart';
import 'presentation/keep_items_dialog.dart';
import 'presentation/payment_logo.dart';
import 'presentation/payment_plan_dialog.dart';
import 'presentation/payment_process_dialog.dart';
import '../../core/widgets/button_label.dart';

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
            bottom: false,
            // As in the cart: the screen's content on top, and the bag with
            // the totals and the actions in a panel docked at the bottom. The
            // panel opens upward onto the list of items, up to most of the
            // screen; the payment methods scroll under it rather than being
            // squeezed.
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KioskTokens.spaceL,
                      KioskTokens.spaceL,
                      KioskTokens.spaceL,
                      KioskTokens.spaceM,
                    ),
                    child: _Header(l10n: l10n),
                  ),
                  Expanded(
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                            KioskTokens.spaceL,
                            KioskTokens.spaceS,
                            KioskTokens.spaceL,
                            KioskTokens.spaceL,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: _ChooseMethodHeading(
                              l10n: l10n,
                              // Splitting needs a second method to pay the
                              // rest with.
                              showSplitHint: cardOffered && options.length > 1,
                            ),
                          ),
                        ),
                        // Without the card there is nothing to pay with yet.
                        if (!cardOffered)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: _PaymentUnavailable(l10n: l10n),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(
                              KioskTokens.spaceL,
                              0,
                              KioskTokens.spaceL,
                              KioskTokens.spaceM,
                            ),
                            sliver: SliverGrid.builder(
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
                                  l10n: l10n,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  _TotalsCard(
                    total: session.total,
                    subtotal: session.subtotalBeforeMemberDiscount,
                    discountPct: session.memberDiscountPct,
                    allocated: payment.allocated,
                    remaining: remaining,
                    items: session.items,
                    itemCount: session.itemCount,
                    fmt: fmt,
                    // Up to 90% of the screen, always leaving the header.
                    maxHeight: math.min(
                      constraints.maxHeight * 0.9,
                      constraints.maxHeight - _headerReserve,
                    ),
                    actions: _Footer(l10n: l10n),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Height kept for the header (with its padding) above the open panel.
  static const double _headerReserve = 112;
}

/// The screen's call to action: a bold "choose how to pay" title, and — when
/// there is more than one method — a note that the bill can be split.
class _ChooseMethodHeading extends StatelessWidget {
  const _ChooseMethodHeading({required this.l10n, required this.showSplitHint});
  final AppLocalizations l10n;
  final bool showSplitHint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: Text(
                l10n.paymentSelectMethods,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                  letterSpacing: -0.5,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
        if (showSplitHint) ...[
          const SizedBox(height: 12),
          // A quiet subtitle, lined up with the title's text (past the bar).
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 8 + KioskTokens.spaceS,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 26,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.paymentSplitHint,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w400,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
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

/// The panel docked at the bottom of the payment screen, styled like the
/// cart's footer: the bag (item count and thumbnails), the totals, and the
/// screen's [actions]. Tapping the bag row opens the panel upward, accordion
/// style, onto the list of items (read-only); tapping it again closes it.
class _TotalsCard extends StatefulWidget {
  const _TotalsCard({
    required this.total,
    required this.subtotal,
    required this.discountPct,
    required this.allocated,
    required this.remaining,
    required this.items,
    required this.itemCount,
    required this.fmt,
    required this.maxHeight,
    required this.actions,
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

  /// The tallest the panel may grow (with the list of items open); the list
  /// scrolls only when its items don't fit in it.
  final double maxHeight;

  /// The buttons at the bottom of the panel.
  final Widget actions;

  @override
  State<_TotalsCard> createState() => _TotalsCardState();
}

class _TotalsCardState extends State<_TotalsCard>
    with SingleTickerProviderStateMixin {
  /// Opens and closes the list of items. A size transition over the list laid
  /// out once (rather than animating the panel's size around a list rebuilt
  /// and re-laid out every frame) keeps it smooth, and the items stay in view
  /// while the panel closes over them.
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: KioskTokens.motionMedium,
  );
  late final Animation<double> _reveal = CurvedAnimation(
    parent: _expand,
    curve: Curves.easeInOutCubic,
  );

  /// Where the panel is heading: open, or closed.
  bool _expanded = false;

  void _setExpanded(bool expanded) {
    if (expanded == _expanded) return;
    setState(() => _expanded = expanded);
    if (MediaQuery.disableAnimationsOf(context)) {
      _expand.value = expanded ? 1 : 0;
    } else if (expanded) {
      _expand.forward();
    } else {
      _expand.reverse();
    }
  }

  @override
  void dispose() {
    _expand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.total;
    final subtotal = widget.subtotal;
    final discountPct = widget.discountPct;
    final allocated = widget.allocated;
    final remaining = widget.remaining;
    final items = widget.items;
    final fmt = widget.fmt;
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
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      padding: EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        widget.items.isEmpty ? KioskTokens.spaceM : 12,
        KioskTokens.spaceL,
        // Clear the system navigation bar.
        KioskTokens.spaceL + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(KioskTokens.radiusLarge),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 24,
            offset: const Offset(0, -8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (items.isNotEmpty) ...[
            // A grab handle and the bag row: tap, or swipe up / down, to open
            // or close the list of items.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity.abs() < 200 || (velocity < 0) == _expanded) {
                  return;
                }
                HapticFeedback.selectionClick();
                _setExpanded(velocity < 0);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: _ExpandTab(
                      expanded: _expanded,
                      onTap: () => _setExpanded(!_expanded),
                    ),
                  ),
                  const SizedBox(height: KioskTokens.spaceXS),
                  _CartPreview(
                    items: items,
                    itemCount: widget.itemCount,
                    onCard: onCard,
                    muted: muted,
                    expanded: _expanded,
                    onTap: () => _setExpanded(!_expanded),
                  ),
                ],
              ),
            ),
            // The list of items, opening between the bag row and the totals:
            // as tall as its items, up to the room the panel has. Built only
            // while open or moving.
            Flexible(
              child: AnimatedBuilder(
                animation: _expand,
                builder: (context, list) => _expand.isDismissed
                    ? const SizedBox(width: double.infinity)
                    : SizeTransition(
                        sizeFactor: _reveal,
                        alignment: Alignment.topCenter,
                        child: list,
                      ),
                child: RepaintBoundary(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(
                      vertical: KioskTokens.spaceS,
                    ),
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: KioskTokens.spaceS),
                    itemBuilder: (_, index) => ProductCard(
                      key: ValueKey(items[index].lineId),
                      item: items[index],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: KioskTokens.spaceS),
            Container(height: 1, color: divider),
            const SizedBox(height: KioskTokens.spaceM),
          ],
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
          const SizedBox(height: KioskTokens.spaceM),
          widget.actions,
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
    required this.onCard,
    required this.muted,
    required this.expanded,
    required this.onTap,
  });

  final List<CartItem> items;
  final int itemCount;
  final Color onCard;
  final Color muted;

  /// Whether the list of items is open.
  final bool expanded;

  /// Opens / closes the list of items.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final toggleLabel = expanded
        ? l10n.checkoutItemsHide
        : l10n.checkoutItemsShow;
    final scheme = Theme.of(context).colorScheme;
    const thumbSize = 56.0;
    const overlap = 14.0;
    const step = thumbSize - overlap;

    // The whole row opens the list of items.
    final row = Row(
      children: [
        // The item count at the start border: the number, in the total
        // amount's font and a step bolder, then "items in the basket" on the
        // same baseline.
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '$itemCount',
              maxLines: 1,
              // The total amount's style (see [_TotalsCard]), heavier.
              style: Theme.of(context).textTheme.displayLarge?.copyWith(
                // Softened, so it doesn't compete with the total amount.
                color: onCard.withValues(alpha: 0.8),
                fontWeight: FontWeight.w900,
                height: 1.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: KioskTokens.spaceXS),
            Text(
              l10n.checkoutItemsInBag(itemCount),
              maxLines: 1,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(width: KioskTokens.spaceM),
        // The thumbnails fill the remaining room, pushed to the end border:
        // as many as fit, the last slot a "+N" when some don't.
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fit = constraints.maxWidth < thumbSize
                  ? 0
                  : ((constraints.maxWidth - thumbSize) / step).floor() + 1;
              final shownCount = items.length <= fit
                  ? items.length
                  : (fit - 1).clamp(0, items.length);
              final overflow = items.length - shownCount;
              final slots = shownCount + (overflow > 0 ? 1 : 0);
              if (slots == 0) return const SizedBox.shrink();
              return Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SizedBox(
                  width: thumbSize + (slots - 1) * step,
                  height: thumbSize,
                  child: Stack(
                    children: [
                      for (var i = 0; i < shownCount; i++)
                        PositionedDirectional(
                          start: i * step,
                          child: _Thumb(item: items[i], size: thumbSize),
                        ),
                      if (overflow > 0)
                        PositionedDirectional(
                          start: shownCount * step,
                          child: Container(
                            width: thumbSize,
                            height: thumbSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: scheme.primary.withValues(alpha: 0.10),
                              border: Border.all(
                                color: scheme.surfaceContainerHigh,
                                width: 2,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '+$overflow',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      expanded: expanded,
      label: toggleLabel,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: KioskTokens.spaceXS),
            child: row,
          ),
        ),
      ),
    );
  }
}

/// The tab at the top-center of the bottom panel that opens it: an arrow
/// pointing up (the panel opens upward), flipping once open.
class _ExpandTab extends StatelessWidget {
  const _ExpandTab({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      expanded: expanded,
      label: expanded ? l10n.checkoutItemsHide : l10n.checkoutItemsShow,
      excludeSemantics: true,
      child: Material(
        color: scheme.primary.withValues(alpha: expanded ? 0.16 : 0.10),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            width: 88,
            height: 32,
            child: AnimatedRotation(
              turns: expanded ? 0.5 : 0,
              duration: KioskTokens.motionMedium,
              curve: Curves.easeInOutCubic,
              child: Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 32,
                color: scheme.primary,
              ),
            ),
          ),
        ),
      ),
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
    required this.l10n,
  });

  final _PaymentOption option;
  final double amount;
  final double total;
  final AppLocalizations l10n;

  /// Content sizes as a share of the card's width, so the card's content
  /// follows the card: bigger when two cards share a row, smaller with three,
  /// and proportional to the screen either way. Clamped so text stays readable
  /// on a narrow card and doesn't balloon on a wide one.
  static double _iconSizeFor(double w) => (w * 0.30).clamp(56.0, 160.0);
  static double _titleSizeFor(double w) => (w * 0.062).clamp(15.0, 32.0);

  /// Where the logo sits in the space above the name: a little above that
  /// space's centre, leaving clear room between the logo and the name.
  static const Alignment _logoAlignment = Alignment(0, -0.2);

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
    // The card brands are several small logos sharing that area, so they get
    // a larger one to read as well as a single gift-card logo.
    final brandsWidth = width * 0.86;
    final brandsHeight = logoHeight * 1.3;
    final spacing = width * 0.04;
    final isActive = amount > 0.005;
    final canStartPayment = total > 0.005;

    final borderRadius = BorderRadius.circular(
      math.min(KioskTokens.radiusLarge, width * 0.08),
    );

    final cardColor = isActive ? scheme.primary : Colors.white;
    final titleColor = isActive
        ? scheme.onPrimary
        : scheme.onSurface.withValues(alpha: 0.72);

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
            padding: EdgeInsets.fromLTRB(
              spacing,
              spacing,
              spacing,
              spacing * 1.5,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // The brands the card stands for, so they read from a step
                // back: the accepted card brands, or the gift card's own logo.
                // It takes the space above the text, near the card's middle;
                // scaled down rather than overflowing on a short card.
                Expanded(
                  child: Align(
                    alignment: _logoAlignment,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: switch (option) {
                        _CardOption() => _CardBrandGrid(
                          brands: ref.watch(cardBrandsProvider),
                          width: brandsWidth,
                          height: brandsHeight,
                        ),
                        _GiftCardOption(:final program) => PaymentLogo(
                          asset: program.logoAsset,
                          semanticLabel: program.brandName,
                          width: logoWidth,
                          height: logoHeight,
                        ),
                      },
                    ),
                  ),
                ),
                // The name at the bottom of the card.
                Text(
                  switch (option) {
                    _CardOption() => PaymentMethod.creditCard.label(l10n),
                    _GiftCardOption() => PaymentMethod.giftCard.label(l10n),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The accepted card brands' logos ([brands], as set in the dashboard) as the
/// credit card's main image: borderless white badges filling [width] ×
/// [height] — one row for up to three, else two rows (a short last row
/// centred) — each logo contained in its badge so the wide ones (Isracard) and
/// the round or square ones (Diners, Amex) sit evenly. With no brand chosen, a
/// plain card icon.
class _CardBrandGrid extends StatelessWidget {
  const _CardBrandGrid({
    required this.brands,
    required this.width,
    required this.height,
  });

  final List<CardBrand> brands;
  final double width;
  final double height;

  /// The most logos on a single row.
  static const int _maxSingleRow = 3;

  @override
  Widget build(BuildContext context) {
    final gap = height * 0.08;
    if (brands.isEmpty) {
      return SizedBox(
        width: width,
        height: height,
        child: Icon(
          Icons.credit_card_rounded,
          size: height * 0.8,
          color: Theme.of(context).colorScheme.primary,
        ),
      );
    }
    final columns = brands.length <= _maxSingleRow
        ? brands.length
        : (brands.length / 2).ceil();
    final rows = (brands.length / columns).ceil();
    final badgeWidth = (width - gap * (columns - 1)) / columns;
    final badgeHeight = (height - gap * (rows - 1)) / rows;
    // Slim margins, so the logos fill most of their badge.
    final padH = badgeWidth * 0.08;
    final padV = badgeHeight * 0.13;

    Widget badge(CardBrand brand) => Container(
      width: badgeWidth,
      height: badgeHeight,
      padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
      decoration: BoxDecoration(
        color: Colors.white,
        // No outline: the logos stand on their own (the white keeps them
        // readable on the selected, coloured card).
        borderRadius: BorderRadius.circular(badgeHeight * 0.2),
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
                  var i = row * columns;
                  i < math.min((row + 1) * columns, brands.length);
                  i++
                ) ...[
                  if (i > row * columns) SizedBox(width: gap),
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
            child: ButtonLabel(l10n.cancel.toUpperCase()),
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
            child: ButtonLabel(l10n.back.toUpperCase()),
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

  // How many payments, when this store lets a sale of this size be split (the
  // terminal must support it). Asked before the card, so the sale goes to the
  // terminal with its credit terms; back cancels.
  var plan = PaymentPlan.single;
  final plans = ref.read(installmentPolicyProvider).plansFor(total);
  if (plans.length > 1) {
    final chosen = await showPaymentPlanDialog(
      context,
      total: total,
      plans: plans,
    );
    if (chosen == null || !context.mounted) return;
    plan = chosen;
  }

  HapticFeedback.mediumImpact();
  // Capture notifiers + the router BEFORE the await. The `context` we were
  // handed comes from the payment-tile widget, which is rebuilt/deactivated
  // during the sale — so it is NOT safe to use after the dialog closes. The
  // GoRouter, by contrast, is tied to the app shell and survives.
  final paymentProcess = ref.read(paymentProcessControllerProvider.notifier);
  final deactivation = ref.read(deactivationControllerProvider.notifier);
  final detach = ref.read(detachControllerProvider.notifier);
  final session = ref.read(sessionControllerProvider.notifier);
  final router = GoRouter.of(context);
  final success = await showPaymentProcessDialog(
    context: context,
    amount: total,
    method: method,
    plan: plan,
  );
  paymentProcess.reset();
  // Clear the tag-deactivation and detach state so the next sale starts fresh.
  deactivation.reset();
  detach.reset();

  // A successful sale (payment done + tags deactivated + detached) ends with
  // the dialog's own thank-you stage; then home for the next customer.
  if (!success) return;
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
