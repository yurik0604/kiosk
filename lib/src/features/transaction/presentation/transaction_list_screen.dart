import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/format/currency.dart';
import '../../../core/network/connectivity_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/remote_sales_controller.dart';
import '../data/sale_sync_service.dart';
import '../data/transaction_query_controller.dart';
import '../data/transaction_repository.dart';
import '../domain/transaction_enums.dart';
import '../domain/txn_record.dart';
import 'remote_sales_view.dart';
import 'transaction_detail_screen.dart';
import '../../../core/widgets/button_label.dart';

/// Staff browser for the kiosk's sales: one list, from wherever the sales are.
///
/// - **Online**: this kiosk's sales as the backend holds them
///   (`GET /v1/sales/`), newest first, cursor-paged as the list scrolls. The
///   kiosk deletes a sale once the backend has it, so this is where sent sales
///   are.
/// - **Offline, or the server can't be reached**: what the kiosk holds — sales
///   not sent yet and payment attempts that never became a sale (declined,
///   cancelled, awaiting staff) — with a notice saying so.
///
/// While online, records only the kiosk holds are invisible in the server's
/// list, so a notice counts them and opens them (and goes back). It tells what
/// needs action (not sent yet, waiting for staff) apart from unsuccessful
/// payment attempts, which are never sent and are cleared after
/// `SaleSyncService.attemptRetention`.
///
/// One search field: a receipt number, phone or reference, or a sold tag's EPC
/// (recognized by its shape, see `looksLikeEpc`).
class TransactionListScreen extends ConsumerStatefulWidget {
  const TransactionListScreen({super.key});

  @override
  ConsumerState<TransactionListScreen> createState() =>
      _TransactionListScreenState();
}

class _TransactionListScreenState extends ConsumerState<TransactionListScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  /// Staff opened the kiosk's own records while online.
  bool _showKioskRecords = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(transactionQueryControllerProvider.notifier).loadItems();
        ref.read(remoteSalesControllerProvider.notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final text = _searchController.text;
      ref.read(transactionQueryControllerProvider.notifier).setQuery(text);
      ref.read(remoteSalesControllerProvider.notifier).setQuery(text);
    });
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(transactionQueryControllerProvider.notifier).setQuery('');
    ref.read(remoteSalesControllerProvider.notifier).setQuery('');
  }

  Future<void> _refreshBoth() async {
    await Future.wait([
      ref.read(transactionQueryControllerProvider.notifier).refresh(),
      ref.read(remoteSalesControllerProvider.notifier).refresh(),
    ]);
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      final m = notification.metrics;
      if (m.pixels >= m.maxScrollExtent - 200) {
        final state = ref.read(transactionQueryControllerProvider);
        if (state.hasMore && !state.isLoading) {
          ref
              .read(transactionQueryControllerProvider.notifier)
              .loadItems(loadMore: true);
        }
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // Back online: the server's list again, fresh.
    ref.listen(connectivityControllerProvider.select((s) => s.status), (
      prev,
      next,
    ) {
      if (prev != ConnectivityStatus.online && next.isOnline) {
        ref.read(remoteSalesControllerProvider.notifier).refresh();
      }
    });

    final state = ref.watch(transactionQueryControllerProvider);
    final controller = ref.read(transactionQueryControllerProvider.notifier);
    final remote = ref.watch(remoteSalesControllerProvider);
    final offline =
        ref.watch(connectivityControllerProvider.select((s) => s.status)) ==
        ConnectivityStatus.offline;
    // The first page failed: nothing from the server to show.
    final serverDown = remote.error != null && remote.isEmpty;
    final showLocal = offline || serverDown || _showKioskRecords;
    // What the kiosk holds (whatever the search): what the notice counts.
    final held = ref.watch(transactionRepositoryProvider).heldCounts();
    final l10n = AppLocalizations.of(context);
    final attemptsText = l10n.txnNoticeAttempts(
      held.attempts,
      SaleSyncService.attemptRetention.inDays,
    );

    final _Notice? notice = offline
        ? _Notice(icon: Icons.cloud_off_rounded, text: l10n.txnNoticeOffline)
        : serverDown
        ? _Notice(
            icon: Icons.cloud_off_rounded,
            text: remote.refused
                ? l10n.txnNoticeRefused
                : l10n.txnNoticeUnreachable,
            actionLabel: l10n.txnNoticeRetry,
            onAction: ref.read(remoteSalesControllerProvider.notifier).refresh,
          )
        : _showKioskRecords
        ? _Notice(
            icon: Icons.tablet_android_rounded,
            text: l10n.txnNoticeKioskOnly,
            actionLabel: l10n.txnNoticeAllSales,
            onAction: () => setState(() => _showKioskRecords = false),
          )
        : held.needsAction > 0
        ? _Notice(
            icon: Icons.cloud_upload_outlined,
            text: [
              l10n.txnNoticeNeedsAction(held.needsAction),
              if (held.attempts > 0) attemptsText,
            ].join(' '),
            actionLabel: l10n.txnNoticeShow,
            onAction: () => setState(() => _showKioskRecords = true),
          )
        : held.attempts > 0
        ? _Notice(
            icon: Icons.history_rounded,
            text: attemptsText,
            actionLabel: l10n.txnNoticeShow,
            onAction: () => setState(() => _showKioskRecords = true),
          )
        : null;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(onRefresh: _refreshBoth),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KioskTokens.spaceL,
                0,
                KioskTokens.spaceL,
                KioskTokens.spaceS,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SearchBar(
                    controller: _searchController,
                    onClear: _clearSearch,
                  ),
                  if (notice != null) ...[const SizedBox(height: 12), notice],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: showLocal
                  ? _Body(
                      state: state,
                      scrollController: _scrollController,
                      onScroll: _onScroll,
                      onRetry: controller.loadItems,
                      onRefresh: controller.refresh,
                    )
                  : const RemoteSalesView(),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line above the list: where it comes from (or what it leaves out), with
/// an optional action.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(icon, size: 20, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(onPressed: onAction, child: ButtonLabel(actionLabel!)),
          ],
        ),
      ),
    );
  }
}

/// Kiosk-style header matching the Reader Settings screen: a large back button,
/// the screen title, and (on the end edge) a refresh affordance.
class _Header extends StatelessWidget {
  const _Header({required this.onRefresh});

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
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRoutes.home);
                }
              },
            ),
            const SizedBox(width: KioskTokens.spaceM),
            Expanded(
              child: Text(
                'Transactions',
                style: titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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

/// Search field: a receipt number, phone or reference — or a sold tag's EPC.
/// Debounced by the parent; a clear button appears with text.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.onClear});

  final TextEditingController controller;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    // Rebuild on text changes so the clear button appears/disappears live.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: controller.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClear,
                  tooltip: 'Clear',
                )
              : null,
          hintText: 'Search by receipt #, phone or EPC',
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.state,
    required this.scrollController,
    required this.onScroll,
    required this.onRetry,
    required this.onRefresh,
  });

  final TxnQueryState state;
  final ScrollController scrollController;
  final bool Function(ScrollNotification) onScroll;
  final Future<void> Function() onRetry;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (state.error != null && state.isEmpty) {
      return _ErrorState(message: state.error!, onRetry: onRetry);
    }
    if (state.isEmpty && state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.isEmpty) {
      return Center(
        child: Text(
          state.isSearching
              ? 'Nothing on this kiosk matches.'
              : 'Nothing saved on this kiosk: every sale is on the server.',
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: onScroll,
        child: ListView.separated(
          controller: scrollController,
          // +1 for the trailing load-more spinner when more pages remain.
          itemCount: state.results.length + (state.hasMore ? 1 : 0),
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            if (i >= state.results.length) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _TxnTile(record: state.results[i]);
          },
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 64, color: scheme.error),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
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

class _TxnTile extends StatelessWidget {
  const _TxnTile({required this.record});

  final TxnRecord record;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final money = CurrencyFormat.of(
      locale,
      name: record.currencyCode.isEmpty ? 'ILS' : record.currencyCode,
    );
    final when = DateFormat.yMMMd(locale).add_Hm().format(record.createdAt);

    return ListTile(
      leading: _StatusDot(status: record.status),
      title: Text(
        record.displayReference,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '$when · ${record.items.length} item(s)'
        '${record.shopperPhone != null ? ' · ${record.shopperPhone}' : ''}',
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Currency.amount(
            money.format(record.grandTotal),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            record.status.name,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TransactionDetailScreen(uuid: record.uuid),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});

  final TxnStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color color;
    switch (status) {
      case TxnStatus.completed:
        color = const Color(0xFF1F9D55);
      case TxnStatus.approved:
        color = scheme.primary;
      case TxnStatus.pending:
        color = Colors.orange;
      case TxnStatus.declined:
      case TxnStatus.failed:
      case TxnStatus.reviewRequired:
        color = scheme.error;
      case TxnStatus.voided:
      case TxnStatus.refunded:
        color = scheme.onSurfaceVariant;
    }
    return CircleAvatar(radius: 6, backgroundColor: color);
  }
}
