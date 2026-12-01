import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/cancel_session_dialog.dart';
import '../../core/widgets/idle_timeout_detector.dart';
import '../../core/widgets/idle_warning_dialog.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../core/logging/app_logger.dart';
import '../catalog/domain/catalog_item_display.dart';
import '../detacher/data/detach_controller.dart';
import '../erp/data/erp_catalog_source.dart';
import '../erp/data/erp_providers.dart';
import '../session/data/session_controller.dart';
import '../session/domain/cart_item.dart';
import 'data/deactivation_controller.dart';
import 'data/payment_controller.dart';
import 'data/payment_process_controller.dart';
import 'domain/payment_method.dart';
import 'domain/payment_transaction.dart';
import 'presentation/erp_preflight_dialog.dart';
import 'presentation/keep_items_dialog.dart';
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
    final erp = ref.watch(erpConnectorProvider);
    final methods = PaymentMethod.values
        .where((m) => erp.supportsTender(m.txnMethod))
        .toList(growable: false);
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final fmt = NumberFormat.simpleCurrency(
      locale: Localizations.localeOf(context).toString(),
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
                  _Header(l10n: l10n, itemCount: session.itemCount),
                  const SizedBox(height: KioskTokens.spaceL),
                  _TotalsCard(
                    total: session.total,
                    allocated: payment.allocated,
                    remaining: remaining,
                    items: session.items,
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
                  const SizedBox(height: KioskTokens.spaceXS),
                  Text(
                    l10n.paymentSplitHint,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: KioskTokens.spaceM),
                  Expanded(
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: KioskTokens.spaceM,
                            crossAxisSpacing: KioskTokens.spaceM,
                            childAspectRatio: 1.05,
                          ),
                      itemCount: methods.length,
                      itemBuilder: (_, index) {
                        final method = methods[index];
                        return _PaymentMethodTile(
                          method: method,
                          amount: payment.amountFor(method),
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
  const _Header({required this.l10n, required this.itemCount});
  final AppLocalizations l10n;
  final int itemCount;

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
        const Spacer(),
        // Items-count badge, moved up from the totals card.
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: KioskTokens.spaceM,
            vertical: KioskTokens.spaceS,
          ),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shopping_bag_rounded, color: scheme.primary, size: 28),
              const SizedBox(width: KioskTokens.spaceS),
              Text(
                l10n.itemsCount(itemCount),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({
    required this.total,
    required this.allocated,
    required this.remaining,
    required this.items,
    required this.fmt,
  });

  final double total;
  final double allocated;
  final double remaining;
  final List<CartItem> items;
  final NumberFormat fmt;

  static const int _maxThumbs = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final progress = total <= 0 ? 0.0 : (allocated / total).clamp(0.0, 1.0);
    final fullyPaid = remaining < 0.005 && total > 0;
    final hasAllocation = allocated > 0.005;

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
          Text(
            l10n.total.toUpperCase(),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: muted,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.0,
            ),
          ),
          const SizedBox(height: KioskTokens.spaceS),
          Text(
            fmt.format(total),
            style: Theme.of(context).textTheme.displayLarge?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.8,
              height: 1.0,
            ),
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: KioskTokens.spaceL),
            Container(height: 1, color: divider),
            const SizedBox(height: KioskTokens.spaceM),
            _CartPreview(
              items: items,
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
                      Text(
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
                    Text(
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

class _CartPreview extends StatelessWidget {
  const _CartPreview({
    required this.items,
    required this.maxThumbs,
    required this.onCard,
    required this.muted,
  });

  final List<CartItem> items;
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

    final names = items.take(3).map((i) => i.item.name).join(' · ');

    return Row(
      children: [
        SizedBox(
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
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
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
        const SizedBox(width: KioskTokens.spaceM),
        Expanded(
          child: Text(
            names,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: muted, height: 1.3),
          ),
        ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.item, required this.size});

  final CartItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final hasImage = item.item.imgUrl.isNotEmpty;
    Color fallback;
    try {
      final hex = item.item.colorHex.replaceFirst('#', '');
      fallback = hex.length == 6
          ? Color(int.parse('FF$hex', radix: 16))
          : Theme.of(context).colorScheme.tertiary;
    } catch (_) {
      fallback = Theme.of(context).colorScheme.tertiary;
    }
    final radius = BorderRadius.circular(size / 4);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(borderRadius: radius, color: fallback),
      clipBehavior: Clip.antiAlias,
      child: hasImage
          ? Image.network(
              item.item.imgUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const SizedBox.shrink();
              },
            )
          : null,
    );
  }
}

class _PaymentMethodTile extends ConsumerWidget {
  const _PaymentMethodTile({
    required this.method,
    required this.amount,
    required this.total,
    required this.fmt,
    required this.l10n,
  });

  final PaymentMethod method;
  final double amount;
  final double total;
  final NumberFormat fmt;
  final AppLocalizations l10n;

  /// Fixed icon-circle diameter, identical across every payment card.
  static const double _iconSize = 112;

  /// Height reserved for a two-line subtitle (fontSize 18 × height 1.3),
  /// so single-line subtitles occupy the same space and cards stay aligned.
  static const double _subtitleHeight = 48;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final isActive = amount > 0.005;
    final canStartPayment = total > 0.005;

    final borderRadius = BorderRadius.circular(KioskTokens.radiusLarge);

    final cardColor = isActive ? scheme.primary : Colors.white;
    final iconBg = isActive
        ? Colors.white.withValues(alpha: 0.18)
        : scheme.primary.withValues(alpha: 0.10);
    final iconColor = isActive ? scheme.onPrimary : scheme.primary;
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
              ? () => runPaymentFlow(
                  context: context,
                  ref: ref,
                  method: method,
                  total: total,
                )
              : null,
          child: Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceS),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Fixed-size icon so every card's icon is identical, regardless
                // of how many lines the subtitle wraps to.
                SizedBox(
                  width: _iconSize,
                  height: _iconSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: _iconSize,
                        height: _iconSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: iconBg,
                        ),
                      ),
                      Container(
                        width: _iconSize * 0.72,
                        height: _iconSize * 0.72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isActive
                              ? Colors.white.withValues(alpha: 0.10)
                              : scheme.primary.withValues(alpha: 0.06),
                        ),
                      ),
                      Icon(
                        method.icon,
                        size: _iconSize * 0.52,
                        color: iconColor,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceM),
                Text(
                  method.label(l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                    letterSpacing: -0.4,
                    fontSize: 34,
                  ),
                ),
                const SizedBox(height: 4),
                // Reserve a fixed 2-line height so single-line subtitles occupy
                // the same space and titles/icons stay aligned across cards.
                SizedBox(
                  height: _subtitleHeight,
                  child: Text(
                    isActive ? fmt.format(amount) : method.subtitle(l10n),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: subtitleColor,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                      fontSize: 18,
                      height: 1.3,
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
  final erp = ref.read(erpConnectorProvider);
  if (erp.isEnabled) {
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

  // On a successful sale (payment done + tags deactivated + detached), thank
  // the shopper and return to home for the next customer. The thank-you dialog auto-closes.
  if (!success) return;
  final navContext = rootNavigator.context;
  if (!navContext.mounted) return;
  await showThankYouDialog(context: navContext, showTakeItems: !itemsDetached);
  session.reset();
  // The router is app-shell-scoped (not a widget BuildContext), so it's safe to
  // use across the await above; navigate home for the next customer.
  router.go(AppRoutes.home);
}
