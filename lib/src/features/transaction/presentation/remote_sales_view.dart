import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/format/currency.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../data/remote_sales_controller.dart';
import '../domain/remote_sale.dart';
import 'remote_sale_detail_screen.dart';
import '../../../core/widgets/button_label.dart';

/// The Transactions screen's online list: this kiosk's sales as the backend
/// holds them, newest first, loaded page by page as the list scrolls.
class RemoteSalesView extends ConsumerStatefulWidget {
  const RemoteSalesView({super.key});

  @override
  ConsumerState<RemoteSalesView> createState() => _RemoteSalesViewState();
}

class _RemoteSalesViewState extends ConsumerState<RemoteSalesView> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 200) {
      ref.read(remoteSalesControllerProvider.notifier).load(loadMore: true);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(remoteSalesControllerProvider);
    final controller = ref.read(remoteSalesControllerProvider.notifier);

    if (state.error != null && state.isEmpty) {
      return _Message(
        icon: Icons.cloud_off_rounded,
        text: 'Could not load the sales from the server.\n${state.error}',
        action: FilledButton.icon(
          onPressed: controller.refresh,
          icon: const Icon(Icons.refresh_rounded),
          label: const ButtonLabel('Retry'),
        ),
      );
    }
    if (state.isEmpty && state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.isEmpty) {
      return _Message(
        icon: Icons.receipt_long_outlined,
        text: state.isSearching
            ? 'No sale in the last year matches.'
            : 'No sales in the last 30 days.',
      );
    }

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ListView.separated(
          controller: _scrollController,
          itemCount: state.results.length + (state.hasMore ? 1 : 0),
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            if (i >= state.results.length) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _RemoteSaleTile(sale: state.results[i]);
          },
        ),
      ),
    );
  }
}

class _RemoteSaleTile extends StatelessWidget {
  const _RemoteSaleTile({required this.sale});

  final RemoteSale sale;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final money = CurrencyFormat.of(locale, name: sale.currency);
    final when = DateFormat.yMMMd(locale).add_Hm().format(sale.approvedAt);
    final scheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: CircleAvatar(
        radius: 6,
        backgroundColor: sale.status == 'completed'
            ? const Color(0xFF1F9D55)
            : scheme.primary,
      ),
      title: Text(
        sale.receiptNumber,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '$when · ${sale.itemCount} item(s)'
        '${sale.shopperPhone.isNotEmpty ? ' · ${sale.shopperPhone}' : ''}',
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Currency.amount(
            money.format(sale.grandTotal),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            _erpLabel(sale),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RemoteSaleDetailScreen(saleId: sale.id),
        ),
      ),
    );
  }
}

String _erpLabel(RemoteSale sale) => switch (sale.erpStatus) {
  ErpSyncStatus.posted => 'Invoice ${sale.invoiceNumber ?? ''}'.trim(),
  ErpSyncStatus.pending => 'Invoice pending',
  ErpSyncStatus.failed => 'Invoice failed',
  ErpSyncStatus.notRequired => sale.status,
};

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 64,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
