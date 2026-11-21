import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/format/currency.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../erp/data/erp_providers.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../data/transaction_repository.dart';
import '../domain/txn_line_item.dart';
import '../domain/txn_payment.dart';
import '../domain/txn_record.dart';

/// Full drill-down for a single transaction — the "restore any operation" view.
/// Shows identity, timing, customer, money, line items (with EPCs), and the
/// verbatim terminal payment response, so any purchase can be reconstructed.
class TransactionDetailScreen extends ConsumerWidget {
  const TransactionDetailScreen({super.key, required this.uuid});

  final String uuid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.read(transactionRepositoryProvider).findByUuid(uuid);

    if (record == null) {
      return const Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _Header(title: 'Transaction'),
              Expanded(child: Center(child: Text('Transaction not found.'))),
            ],
          ),
        ),
      );
    }

    final locale = Localizations.localeOf(context).toString();
    final money = CurrencyFormat.of(
      locale,
      name: record.currencyCode.isEmpty ? 'ILS' : record.currencyCode,
    );
    final dateFmt = DateFormat.yMMMd(locale).add_Hms();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(title: record.receiptNumber),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _Section(
                    title: 'Overview',
                    rows: [
                      _row('Status', record.status.name),
                      if (record.statusReason != null)
                        _row('Status reason', record.statusReason!),
                      _row('Receipt #', record.receiptNumber),
                      if (record.invoiceNumber != null)
                        _row('Invoice #', record.invoiceNumber!),
                      _row('UUID', record.uuid),
                    ],
                  ),
                  if (record.erpReference != null ||
                      record.erpStatus != ErpSyncStatus.notRequired)
                    _ErpSection(uuid: record.uuid, dateFmt: dateFmt),
                  _Section(
                    title: 'Timing',
                    rows: [
                      _row(
                        'Session start',
                        _fmtDate(dateFmt, record.sessionStartedAt),
                      ),
                      _row(
                        'Session end',
                        _fmtDate(dateFmt, record.sessionEndedAt),
                      ),
                      _row('Approved', _fmtDate(dateFmt, record.approvedAt)),
                      _row('Completed', _fmtDate(dateFmt, record.completedAt)),
                      _row('Duration', _fmtDuration(record.sessionDurationMs)),
                    ],
                  ),
                  _Section(
                    title: 'Customer',
                    rows: [
                      _row('Type', record.isAnonymous ? 'Anonymous' : 'Member'),
                      if (record.memberFullName != null)
                        _row('Member', record.memberFullName!),
                      if (record.memberTier != null)
                        _row('Tier', record.memberTier!),
                      if (record.shopperPhone != null)
                        _row('Phone', record.shopperPhone!),
                      _row('Phone source', record.phoneCaptureSource.name),
                      _row('PII consent', record.piiConsent ? 'Yes' : 'No'),
                    ],
                  ),
                  _Section(
                    title: 'Store',
                    rows: [
                      _row(
                        'Kiosk',
                        '${record.kioskName} (${record.kioskSlug})',
                      ),
                      if (record.storeLocationLabel != null)
                        _row('Location', record.storeLocationLabel!),
                      if (record.operatorUserId != null)
                        _row('Operator', record.operatorUserId!),
                      if (record.tenantSlug != null)
                        _row('Tenant', record.tenantSlug!),
                    ],
                  ),
                  _Section(
                    title: 'Money',
                    rows: [
                      _row('Subtotal', money.format(record.subtotal)),
                      if (record.memberDiscountAmount != 0)
                        _row(
                          'Member discount',
                          money.format(
                            record.memberDiscountAmount,
                            signed: true,
                          ),
                        ),
                      if (record.taxTotal != 0)
                        _row('Tax', money.format(record.taxTotal)),
                      _row('Grand total', money.format(record.grandTotal)),
                      _row('Tendered', money.format(record.amountTendered)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Items (${record.items.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  ...record.items.map(
                    (i) => _LineItemTile(item: i, money: money),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Payments (${record.payments.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  ...record.payments.map(
                    (p) => _PaymentTile(payment: p, money: money),
                  ),
                  const SizedBox(height: 24),
                  _ReceiptSummary(record: record),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static _RowData _row(String label, String value) => _RowData(label, value);

  static String _fmtDate(DateFormat fmt, DateTime? d) =>
      d == null ? '—' : fmt.format(d);

  static String _fmtDuration(int? ms) {
    if (ms == null) return '—';
    final d = Duration(milliseconds: ms);
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m}m ${s}s';
  }
}

/// Kiosk-style header matching the Transactions list screen: a large back
/// button followed by the screen title.
class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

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
                // This screen is pushed imperatively (Navigator.push from the
                // list), so pop the Navigator stack; fall back to the home
                // route only when there's nothing to pop.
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
              child: Text(
                title,
                style: titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowData {
  const _RowData(this.label, this.value);
  final String label;
  final String value;
}

/// ERP posting state for one sale, with a staff "retry now" for sales that
/// are queued or were rejected. Re-reads the record after a retry.
class _ErpSection extends ConsumerStatefulWidget {
  const _ErpSection({required this.uuid, required this.dateFmt});

  final String uuid;
  final DateFormat dateFmt;

  @override
  ConsumerState<_ErpSection> createState() => _ErpSectionState();
}

class _ErpSectionState extends ConsumerState<_ErpSection> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    final sync = ref.read(erpSyncServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    String message;
    if (!sync.requeue(widget.uuid)) {
      final record = ref
          .read(transactionRepositoryProvider)
          .findByUuid(widget.uuid);
      message = record?.erpLastError ?? 'Nothing to retry.';
    } else {
      final outcome = await sync.syncTransaction(widget.uuid);
      message = outcome.isPosted
          ? 'Posted to ERP as document ${outcome.documentNumber}.'
          : 'ERP post failed: ${outcome.error?.message ?? outcome.skipped}';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final record = ref
        .read(transactionRepositoryProvider)
        .findByUuid(widget.uuid);
    if (record == null) return const SizedBox.shrink();
    final status = record.erpStatus;
    final canRetry =
        record.approvedAt != null &&
        (status == ErpSyncStatus.pending || status == ErpSyncStatus.failed) &&
        ref.watch(erpConnectorProvider).isEnabled;

    String fmt(DateTime? d) => d == null ? '—' : widget.dateFmt.format(d);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          title: 'ERP',
          rows: [
            _RowData('Status', status.name),
            if (record.erpReference != null)
              _RowData('Reference', record.erpReference!),
            if (status == ErpSyncStatus.posted && record.invoiceNumber != null)
              _RowData('Document #', record.invoiceNumber!),
            _RowData('Posted', fmt(record.erpPostedAt)),
            if (record.erpLastError != null)
              _RowData('Last error', record.erpLastError!),
            if (record.erpInvoiceSmsSentAt != null)
              _RowData('Invoice SMS', fmt(record.erpInvoiceSmsSentAt)),
          ],
        ),
        if (canRetry)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.icon(
              onPressed: _busy ? null : _retry,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
              label: const Text('Retry ERP post now'),
            ),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});

  final String title;
  final List<_RowData> rows;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const Divider(),
            ...rows.map(
              (r) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 130,
                      child: Text(
                        r.label,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: SelectableText(
                        r.value,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineItemTile extends StatelessWidget {
  const _LineItemTile({required this.item, required this.money});

  final TxnLineItem item;
  final CurrencyFormat money;

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[
      if (item.variantLabel.isNotEmpty) item.variantLabel,
      if (item.barcode.isNotEmpty) 'barcode ${item.barcode}',
      if (item.epc != null) 'EPC ${item.epc}',
    ];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(item.productName.isEmpty ? '(unnamed)' : item.productName),
      subtitle: subtitleParts.isEmpty ? null : Text(subtitleParts.join(' · ')),
      trailing: Currency.amount(
        money.format(item.lineTotal),
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({required this.payment, required this.money});

  final TxnPayment payment;
  final CurrencyFormat money;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        title: Text('${payment.method.name} · ${money.format(payment.amount)}'),
        subtitle: Text(payment.approved ? 'Approved' : 'Not approved'),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Terminal response (verbatim):',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              _pretty(payment.terminalResponseJson),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  static String _pretty(String raw) {
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }
}

class _ReceiptSummary extends StatelessWidget {
  const _ReceiptSummary({required this.record});

  final TxnRecord record;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Receipt', style: Theme.of(context).textTheme.titleMedium),
            const Divider(),
            Text('Delivery: ${record.receiptDelivery.name}'),
            Text('Exchange slip: ${record.exchangeSlipPrinted ? 'yes' : 'no'}'),
            Text('Schema version: ${record.schemaVersion}'),
          ],
        ),
      ),
    );
  }
}
