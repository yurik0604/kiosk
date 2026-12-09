import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/format/currency.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../checkout/data/payment_recovery_service.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../data/sale_sync_providers.dart';
import '../data/transaction_repository.dart';
import '../domain/transaction_enums.dart';
import '../domain/txn_line_item.dart';
import '../domain/txn_payment.dart';
import '../domain/txn_record.dart';
import '../../../core/widgets/button_label.dart';

/// Full drill-down for a single transaction — the "restore any operation" view.
/// Shows identity, timing, customer, money, line items (with EPCs), and the
/// verbatim terminal payment response, so any purchase can be reconstructed.
class TransactionDetailScreen extends ConsumerStatefulWidget {
  const TransactionDetailScreen({super.key, required this.uuid});

  final String uuid;

  @override
  ConsumerState<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState
    extends ConsumerState<TransactionDetailScreen> {
  /// Re-reads the record (after a staff action changed it).
  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final record = ref
        .read(transactionRepositoryProvider)
        .findByUuid(widget.uuid);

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
            _Header(title: record.displayReference),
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
                      _row(
                        'Receipt #',
                        record.receiptNumber.isEmpty
                            ? '— (payment not approved)'
                            : record.receiptNumber,
                      ),
                      if (record.invoiceNumber != null)
                        _row('Invoice #', record.invoiceNumber!),
                      _row('UUID', record.uuid),
                    ],
                  ),
                  if (record.status == TxnStatus.pending ||
                      record.status == TxnStatus.reviewRequired)
                    _PaymentRecoverySection(
                      record: record,
                      onChanged: _refresh,
                    ),
                  if (record.status == TxnStatus.approved ||
                      record.status == TxnStatus.completed)
                    _SaleSyncSection(
                      uuid: record.uuid,
                      dateFmt: dateFmt,
                      onChanged: _refresh,
                    ),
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

/// Staff tools for a payment whose outcome the kiosk lost track of (pending
/// from an interrupted run, or parked for review). "Check with terminal" asks
/// the terminal by the record's merchant reference and applies the recovery
/// rules: no charge → failed; charged but sale unfinished → voided (or review
/// if the terminal can't void).
class _PaymentRecoverySection extends ConsumerStatefulWidget {
  const _PaymentRecoverySection({
    required this.record,
    required this.onChanged,
  });

  final TxnRecord record;
  final VoidCallback onChanged;

  @override
  ConsumerState<_PaymentRecoverySection> createState() =>
      _PaymentRecoverySectionState();
}

class _PaymentRecoverySectionState
    extends ConsumerState<_PaymentRecoverySection> {
  bool _busy = false;

  static const Map<RecoveryResolution, String> _messages = {
    RecoveryResolution.notCharged:
        'The terminal reports no charge. Recorded as failed — the shopper '
        'may pay again.',
    RecoveryResolution.voided:
        'The card was charged but the sale never completed. The charge was '
        'voided on the terminal.',
    RecoveryResolution.completed: 'The sale was completed.',
    RecoveryResolution.reviewRequired:
        'Still needs action — see the reason below.',
    RecoveryResolution.retryLater:
        'The terminal could not be reached. Try again in a moment.',
    RecoveryResolution.skipped: 'Nothing to do for this transaction.',
  };

  Future<void> _check() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final resolution = await ref
        .read(paymentRecoveryServiceProvider)
        .resolve(widget.record.uuid);
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      SnackBar(content: Text(_messages[resolution] ?? resolution.name)),
    );
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final canLookup = ref.read(paymentRecoveryServiceProvider).canLookup;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: scheme.errorContainer,
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.status == TxnStatus.pending
                      ? 'Payment interrupted'
                      : 'Payment needs review',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  record.statusReason ??
                      'The kiosk lost track of this payment. Check the '
                          'terminal before the shopper pays again.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
                if (record.terminalReference != null) ...[
                  const SizedBox(height: 6),
                  SelectableText(
                    'Terminal reference: ${record.terminalReference}',
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: _busy || !canLookup ? null : _check,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.manage_search_rounded),
            label: ButtonLabel(
              canLookup
                  ? 'Check with terminal'
                  : 'This terminal cannot report past charges — check its report',
            ),
          ),
        ),
      ],
    );
  }
}

/// How the sale reached the backend (the system of record) and, through it,
/// the ERP: the delivery state of its sale report, and the ERP state the
/// backend reported back. Staff can resend the report or refresh the ERP
/// state; an ERP rejection itself is fixed and retried on the backend (the
/// sale's hook run), where the integration lives.
class _SaleSyncSection extends ConsumerStatefulWidget {
  const _SaleSyncSection({
    required this.uuid,
    required this.dateFmt,
    required this.onChanged,
  });

  final String uuid;
  final DateFormat dateFmt;
  final VoidCallback onChanged;

  @override
  ConsumerState<_SaleSyncSection> createState() => _SaleSyncSectionState();
}

class _SaleSyncSectionState extends ConsumerState<_SaleSyncSection> {
  bool _busy = false;

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final message = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(SnackBar(content: Text(message)));
    widget.onChanged();
  }

  Future<String> _resend() async {
    final sync = ref.read(saleSyncServiceProvider);
    if (!sync.requeue(widget.uuid)) return 'This sale cannot be sent.';
    final outcome = await sync.syncNow(widget.uuid);
    if (!outcome.isSent) {
      return 'Not delivered: ${outcome.error ?? outcome.skipped}';
    }
    final doc = outcome.invoiceNumber;
    return doc == null
        ? 'Delivered to the server (ERP: ${outcome.state!.erpStatus.name}).'
        : 'Delivered — ERP invoice $doc.';
  }

  Future<String> _refresh() async {
    final outcome = await ref
        .read(saleSyncServiceProvider)
        .refreshStatus(widget.uuid);
    if (!outcome.isSent) return 'Server unreachable: ${outcome.error}';
    return 'ERP status: ${outcome.state!.erpStatus.name}'
        '${outcome.invoiceNumber == null ? '' : ' — invoice ${outcome.invoiceNumber}'}';
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(transactionRepositoryProvider);
    final record = repo.findByUuid(widget.uuid);
    if (record == null) return const SizedBox.shrink();
    final row = repo.outboxFor(widget.uuid, SyncDestination.beServer);
    final delivered = row?.status == OutboxStatus.synced;
    final erp = record.erpStatus;

    String fmt(DateTime? d) => d == null ? '—' : widget.dateFmt.format(d);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          title: 'Server & ERP',
          rows: [
            _RowData('Server', row == null ? 'not queued' : row.status.name),
            if (row != null) _RowData('Attempts', '${row.attemptCount}'),
            if (row?.lastError != null)
              _RowData('Server error', row!.lastError!),
            if (row?.syncedAt != null)
              _RowData('Delivered', fmt(row!.syncedAt)),
            _RowData('ERP', erp.name),
            if (record.erpReference != null)
              _RowData('ERP reference', record.erpReference!),
            if (erp == ErpSyncStatus.posted && record.invoiceNumber != null)
              _RowData('ERP invoice', record.invoiceNumber!),
            if (record.erpPostedAt != null)
              _RowData('ERP posted', fmt(record.erpPostedAt)),
            if (record.erpLastError != null)
              _RowData('ERP error', record.erpLastError!),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!delivered)
                FilledButton.icon(
                  onPressed: _busy ? null : () => _run(_resend),
                  icon: const Icon(Icons.cloud_upload_rounded),
                  label: const ButtonLabel('Send to server now'),
                ),
              if (delivered && erp != ErpSyncStatus.notRequired)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _run(_refresh),
                  icon: const Icon(Icons.sync_rounded),
                  label: const ButtonLabel('Refresh ERP status'),
                ),
              if (_busy)
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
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
