import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/format/currency.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../data/sales_history_api.dart';
import '../domain/remote_sale.dart';
import '../../../core/widgets/button_label.dart';

final remoteSaleDetailProvider = FutureProvider.autoDispose
    .family<RemoteSaleDetail, int>(
      (ref, id) => ref.read(salesHistoryApiProvider).detail(id),
    );

/// One sale as the backend holds it: a summary card leading with the total and
/// the ERP invoice, then what was sold (with the totals), how it was paid, and
/// the sale's reference at the foot.
class RemoteSaleDetailScreen extends ConsumerWidget {
  const RemoteSaleDetailScreen({super.key, required this.saleId});

  final int saleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(remoteSaleDetailProvider(saleId));
    void reload() => ref.invalidate(remoteSaleDetailProvider(saleId));

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              receiptNumber: detail.value?.sale.receiptNumber,
              onRefresh: reload,
            ),
            Expanded(
              child: detail.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => _LoadError(
                  message: error is SalesHistoryException
                      ? error.message
                      : '$error',
                  onRetry: reload,
                ),
                data: (detail) => RefreshIndicator(
                  onRefresh: () =>
                      ref.refresh(remoteSaleDetailProvider(saleId).future),
                  child: _Body(detail: detail),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The kiosk's screen header, as the Transactions screen's: a large back
/// button, the receipt number as the title, and a refresh button on the end
/// edge.
class _Header extends StatelessWidget {
  const _Header({required this.receiptNumber, required this.onRefresh});

  final String? receiptNumber;
  final VoidCallback onRefresh;

  static const double _appBarHeight = 96;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titleStyle = Theme.of(context).textTheme.displayMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
      height: 1.0,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      child: SizedBox(
        height: _appBarHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.arrow_back_rounded),
              color: scheme.onSurfaceVariant,
              onPressed: () {
                final navigator = Navigator.of(context);
                if (navigator.canPop()) {
                  navigator.pop();
                } else {
                  context.go(AppRoutes.home);
                }
              },
            ),
            const SizedBox(width: KioskTokens.spaceM),
            Expanded(
              // On the start side, as the Transactions title (right in RTL),
              // while the receipt number itself reads left to right.
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  receiptNumber ?? 'Sale',
                  textDirection: TextDirection.ltr,
                  style: titleStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceM),
            IconButton(
              iconSize: 32,
              icon: const Icon(Icons.refresh_rounded),
              color: scheme.onSurfaceVariant,
              tooltip: 'Refresh',
              onPressed: onRefresh,
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.detail});

  final RemoteSaleDetail detail;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final money = CurrencyFormat.of(locale, name: detail.sale.currency);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceS,
        KioskTokens.spaceL,
        KioskTokens.spaceXL,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SummaryCard(detail: detail, money: money),
                const SizedBox(height: KioskTokens.spaceM),
                _ItemsCard(detail: detail, money: money),
                const SizedBox(height: KioskTokens.spaceM),
                _PaymentsCard(payments: detail.payments, money: money),
                const SizedBox(height: KioskTokens.spaceM),
                _Reference(uuid: detail.sale.uuid),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Summary
// ---------------------------------------------------------------------------

/// The sale at a glance: the total and the ERP invoice side by side at the same
/// size, then a strip of facts — when, where, the receipt, the shopper.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.detail, required this.money});

  final RemoteSaleDetail detail;
  final CurrencyFormat money;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sale = detail.sale;
    final locale = Localizations.localeOf(context).toString();
    final when = DateFormat.yMMMd(locale).add_Hm();
    final bigNumber = theme.textTheme.displaySmall?.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
    );

    return _CardShell(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceM),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Eyebrow('Total'),
                        const SizedBox(height: KioskTokens.spaceXS),
                        Currency.amount(
                          money.format(sale.grandTotal),
                          style: bigNumber,
                        ),
                        const SizedBox(height: KioskTokens.spaceXS),
                        Wrap(
                          spacing: KioskTokens.spaceXS,
                          runSpacing: KioskTokens.spaceXS,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _StatusPill(status: sale.status),
                            // English text: kept left to right in an RTL
                            // layout, so the count stays before "items".
                            Text(
                              '${sale.itemCount} '
                              '${sale.itemCount == 1 ? 'item' : 'items'}',
                              textDirection: TextDirection.ltr,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(
                    width: KioskTokens.spaceL,
                    color: scheme.outlineVariant,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Eyebrow('Invoice'),
                        const SizedBox(height: KioskTokens.spaceXS),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            sale.invoiceNumber ?? '—',
                            style: bigNumber?.copyWith(
                              color: sale.invoiceNumber == null
                                  ? scheme.outline
                                  : null,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(height: KioskTokens.spaceXS),
                        _ErpState(sale: sale),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: KioskTokens.spaceM,
              vertical: KioskTokens.spaceS,
            ),
            child: Wrap(
              spacing: KioskTokens.spaceL,
              runSpacing: KioskTokens.spaceS,
              children: [
                _Fact(
                  icon: Icons.schedule_rounded,
                  label: 'Paid',
                  value: when.format(sale.approvedAt),
                ),
                if (sale.kioskName.isNotEmpty)
                  _Fact(
                    icon: Icons.storefront_rounded,
                    label: 'Kiosk',
                    value: sale.kioskName,
                  ),
                _Fact(
                  icon: _deliveryIcon(sale.receiptDelivery),
                  label: 'Receipt',
                  value: _deliveryLabel(sale),
                ),
                if (sale.shopperPhone.isNotEmpty)
                  _Fact(
                    icon: Icons.phone_rounded,
                    label: 'Phone',
                    value: sale.shopperPhone,
                    ltr: true,
                  ),
                if (sale.memberName.isNotEmpty)
                  _Fact(
                    icon: Icons.person_rounded,
                    label: 'Member',
                    value: sale.memberName,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static IconData _deliveryIcon(String delivery) => switch (delivery) {
    'print' => Icons.print_rounded,
    'sms' => Icons.sms_rounded,
    _ => Icons.receipt_long_rounded,
  };

  static String _deliveryLabel(RemoteSale sale) =>
      switch (sale.receiptDelivery) {
        'print' => 'Printed',
        'sms' => switch (sale.invoiceSmsStatus) {
          'sent' => 'SMS sent',
          'failed' => 'SMS failed',
          'pending' => 'SMS pending',
          _ => 'By SMS',
        },
        _ => 'None',
      };
}

/// Paid but the receipt step unfinished (amber), or completed (green).
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final completed = status == 'completed';
    final color = completed
        ? KioskTokens.statusOnline
        : const Color(0xFFB26A00);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              completed ? Icons.check_circle_rounded : Icons.timelapse_rounded,
              size: 16,
              color: color,
            ),
            const SizedBox(width: 6),
            Text(
              completed ? 'Completed' : 'Paid',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the ERP invoice stands: a colored dot and its name, the ERP's error
/// below when it failed.
class _ErpState extends StatelessWidget {
  const _ErpState({required this.sale});

  final RemoteSale sale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = switch (sale.erpStatus) {
      ErpSyncStatus.posted => ('Posted', KioskTokens.statusOnline),
      ErpSyncStatus.pending => ('Pending', const Color(0xFFE0A100)),
      ErpSyncStatus.failed => ('Failed', KioskTokens.statusOffline),
      ErpSyncStatus.notRequired => ('Not required', theme.colorScheme.outline),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (sale.erpError case final error?) ...[
          const SizedBox(height: 4),
          Text(
            error,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }
}

/// One fact of the summary's strip: an icon, a small label over its value.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.label,
    required this.value,
    this.ltr = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = Text(
      value,
      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22, color: scheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            ltr
                ? Directionality(textDirection: TextDirection.ltr, child: text)
                : text,
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Items
// ---------------------------------------------------------------------------

/// What was sold, one row per item, then the subtotal, discounts and total.
class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.detail, required this.money});

  final RemoteSaleDetail detail;
  final CurrencyFormat money;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtotal = detail.subtotal;
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(
            icon: Icons.shopping_bag_rounded,
            title: 'Items',
            count: detail.lines.length,
          ),
          const SizedBox(height: KioskTokens.spaceXS),
          for (final (i, line) in detail.lines.indexed) ...[
            if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
            _LineRow(line: line, money: money),
          ],
          Divider(height: KioskTokens.spaceM, color: scheme.outlineVariant),
          if (subtotal != null && detail.discountTotal > 0) ...[
            _TotalRow(label: 'Subtotal', value: money.format(subtotal)),
            _TotalRow(
              label: 'Discounts',
              value: money.format(-detail.discountTotal),
              color: KioskTokens.statusOnline,
            ),
          ],
          _TotalRow(
            label: 'Total',
            value: money.format(detail.sale.grandTotal),
            emphasized: true,
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line, required this.money});

  final RemoteSaleLine line;
  final CurrencyFormat money;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = line.productName.isEmpty ? 'Item' : line.productName;
    final details = [
      if (line.model.isNotEmpty) line.model,
      if (line.variantLabel.isNotEmpty) line.variantLabel,
      if (line.quantity != 1) 'Qty ${line.quantity}',
    ].join(' · ');
    final discounted = line.discount > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KioskTokens.spaceS),
      child: Row(
        children: [
          // The product's initial on a soft tile, as the catalog shows a
          // product without a photo.
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
            ),
            child: Text(
              name.characters.first.toUpperCase(),
              style: theme.textTheme.titleLarge?.copyWith(
                color: scheme.onSecondaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: KioskTokens.spaceS),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: KioskTokens.spaceS),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Currency.amount(
                money.format(line.lineTotal),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (discounted)
                Currency.amount(
                  money.format(line.unitPrice * line.quantity),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    this.emphasized = false,
    this.color,
  });

  final String label;
  final String value;
  final bool emphasized;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = emphasized
        ? theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)
        : theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Currency.amount(value, style: style?.copyWith(color: color)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Payments
// ---------------------------------------------------------------------------

/// How it was paid: each payment as a card-like row (brand, last digits,
/// amount), its key approval facts, and the terminal's full answer folded away.
class _PaymentsCard extends StatelessWidget {
  const _PaymentsCard({required this.payments, required this.money});

  final List<RemoteSalePayment> payments;
  final CurrencyFormat money;

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(
            icon: Icons.credit_card_rounded,
            title: payments.length == 1 ? 'Payment' : 'Payments',
          ),
          const SizedBox(height: KioskTokens.spaceS),
          if (payments.isEmpty)
            Text(
              'No payment recorded.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          for (final (i, payment) in payments.indexed) ...[
            if (i > 0) const SizedBox(height: KioskTokens.spaceS),
            _PaymentTile(payment: payment, money: money),
          ],
        ],
      ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({required this.payment, required this.money});

  final RemoteSalePayment payment;
  final CurrencyFormat money;

  /// Shown up front, in this order, when the terminal sent them.
  static const _keyFacts = {
    'approval_number': 'Approval #',
    'voucher_number': 'Voucher #',
    'installments': 'Installments',
    'terminal_number': 'Terminal',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final response = payment.terminalResponse;
    final brand = _text(response['brand_name']);
    final pan = _text(response['masked_pan']) ?? '';
    final last4 = RegExp(r'(\d{4})$').firstMatch(pan)?.group(1);
    final simulated = response['simulated'] == true;
    final facts = [
      for (final MapEntry(:key, :value) in _keyFacts.entries)
        if (_text(response[key]) case final v?) (value, v),
    ];
    final title = brand ?? _methodLabel(payment.method);

    // A Material (not a decorated box) so the fold's ripple shows on it.
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(KioskTokens.radiusSmall + 4),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceS),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [scheme.primary, scheme.tertiary],
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    payment.method == 'gift_card'
                        ? Icons.card_giftcard_rounded
                        : Icons.credit_card_rounded,
                    color: scheme.onPrimary,
                  ),
                ),
                const SizedBox(width: KioskTokens.spaceS),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: KioskTokens.spaceXS,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (last4 != null)
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                '•••• $last4',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: KioskTokens.spaceXS,
                        children: [
                          _Tag(
                            text: payment.approved
                                ? 'Approved'
                                : 'Not approved',
                            color: payment.approved
                                ? KioskTokens.statusOnline
                                : KioskTokens.statusOffline,
                          ),
                          if (simulated)
                            _Tag(
                              text: 'Simulated',
                              color: scheme.onSurfaceVariant,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Currency.amount(
                  money.format(payment.amount),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KioskTokens.spaceS,
                0,
                KioskTokens.spaceS,
                KioskTokens.spaceS,
              ),
              child: Wrap(
                spacing: KioskTokens.spaceL,
                runSpacing: KioskTokens.spaceXS,
                children: [
                  for (final (label, value) in facts)
                    _MiniFact(label: label, value: value),
                ],
              ),
            ),
          if (response.isNotEmpty)
            Theme(
              // No divider lines around the fold.
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: KioskTokens.spaceS,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(
                  KioskTokens.spaceS,
                  0,
                  KioskTokens.spaceS,
                  KioskTokens.spaceS,
                ),
                title: Text(
                  'Terminal details',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                  ),
                ),
                children: [
                  for (final MapEntry(:key, :value) in response.entries)
                    if (_text(value) case final v?)
                      _DetailRow(label: _humanize(key), value: v),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _methodLabel(String method) => switch (method) {
    'credit_card' => 'Credit card',
    'gift_card' => 'Gift card',
    _ => 'Payment',
  };

  /// `approval_number` → "Approval number".
  static String _humanize(String key) {
    final words = key.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return words.isEmpty
        ? key
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.labelMedium?.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
    ),
  );
}

class _MiniFact extends StatelessWidget {
  const _MiniFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          // "Approval #": English, so its "#" stays at the end in RTL.
          textDirection: TextDirection.ltr,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: SelectableText(
              value,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

/// The sale's reference, small at the foot (selectable, for support).
class _Reference extends StatelessWidget {
  const _Reference({required this.uuid});

  final String uuid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SelectableText(
        'Reference  $uuid',
        textDirection: TextDirection.ltr,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.outline,
        ),
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.child,
    this.padding = const EdgeInsets.all(KioskTokens.spaceM),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle({required this.icon, required this.title, this.count});

  final IconData icon;
  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
          ),
          child: Icon(icon, size: 22, color: scheme.onPrimaryContainer),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: KioskTokens.spaceXS),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: Text('$count', style: theme.textTheme.labelLarge),
            ),
          ),
        ],
      ],
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text.toUpperCase(),
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(KioskTokens.spaceL),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 64, color: scheme.outline),
            const SizedBox(height: KioskTokens.spaceS),
            Text(
              'Could not load this sale.\n$message',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: KioskTokens.spaceS),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const ButtonLabel('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String? _text(Object? value) {
  if (value == null || value is Map || value is List) return null;
  final s = value.toString().trim();
  return s.isEmpty ? null : s;
}
