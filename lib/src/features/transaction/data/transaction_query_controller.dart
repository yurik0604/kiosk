import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/txn_record.dart';
import 'transaction_repository.dart';

final _log = AppLogger.instance;

/// Immutable state for the paginated transaction browser.
class TxnQueryState {
  const TxnQueryState({
    this.results = const [],
    this.hasMore = true,
    this.nextCursor,
    this.totalCount = 0,
    this.isLoading = false,
    this.error,
    this.query = '',
    this.byEpc = false,
  });

  final List<TxnRecord> results;
  final bool hasMore;
  final int? nextCursor;
  final int totalCount;
  final bool isLoading;
  final String? error;

  /// The active search term (empty when listing all).
  final String query;

  /// When true, [query] is matched against line-item EPCs instead of the
  /// default receipt-number / phone fields.
  final bool byEpc;

  bool get isEmpty => results.isEmpty;
  bool get isSearching => query.isNotEmpty;

  TxnQueryState copyWith({
    List<TxnRecord>? results,
    bool? hasMore,
    int? nextCursor,
    int? totalCount,
    bool? isLoading,
    String? error,
    bool clearError = false,
    String? query,
    bool? byEpc,
  }) =>
      TxnQueryState(
        results: results ?? this.results,
        hasMore: hasMore ?? this.hasMore,
        nextCursor: nextCursor ?? this.nextCursor,
        totalCount: totalCount ?? this.totalCount,
        isLoading: isLoading ?? this.isLoading,
        error: clearError ? null : (error ?? this.error),
        query: query ?? this.query,
        byEpc: byEpc ?? this.byEpc,
      );
}

final transactionQueryControllerProvider =
    NotifierProvider<TransactionQueryController, TxnQueryState>(
  TransactionQueryController.new,
);

/// Drives the admin transaction browser: a single search field (matching
/// receipt# / phone by default, or EPC when the flag is set) over a
/// cursor-paginated local ObjectBox read — mirroring the catalog list's smart
/// pagination. All queries are fast local lookups via [TransactionRepository].
class TransactionQueryController extends Notifier<TxnQueryState> {
  static const int _pageSize = 50;

  TransactionRepository get _repo =>
      ref.read(transactionRepositoryProvider);

  @override
  TxnQueryState build() => const TxnQueryState();

  /// Load a page. [loadMore] appends the next page; otherwise resets to page 1
  /// under the current [TxnQueryState.query] / [TxnQueryState.byEpc].
  Future<void> loadItems({bool loadMore = false}) async {
    if (state.isLoading) return;
    if (loadMore && !state.hasMore) return;

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final cursor = loadMore ? state.nextCursor : null;
      final page = _repo.page(
        cursor: cursor,
        pageSize: _pageSize,
        search: state.query,
        byEpc: state.byEpc,
      );
      state = state.copyWith(
        results: loadMore ? [...state.results, ...page.items] : page.items,
        hasMore: page.hasMore,
        nextCursor: page.nextCursor,
        totalCount: page.totalCount,
        isLoading: false,
      );
    } catch (e, st) {
      _log.e('Failed to load transactions', error: e, stackTrace: st);
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Set the search term and reload from page 1. No-op when the (trimmed) term
  /// is unchanged and the mode is the same.
  Future<void> setQuery(String term) async {
    final normalized = term.trim();
    if (normalized == state.query) return;
    state = state.copyWith(
      query: normalized,
      results: const [],
      nextCursor: null,
      hasMore: true,
      isLoading: false,
    );
    await loadItems();
  }

  /// Toggle EPC search on/off and reload from page 1 under the current term.
  Future<void> setByEpc(bool byEpc) async {
    if (byEpc == state.byEpc) return;
    state = state.copyWith(
      byEpc: byEpc,
      results: const [],
      nextCursor: null,
      hasMore: true,
      isLoading: false,
    );
    await loadItems();
  }

  /// Re-run the current query from page 1 (pull-to-refresh / manual refresh).
  Future<void> refresh() async {
    state = state.copyWith(
      results: const [],
      nextCursor: null,
      hasMore: true,
      isLoading: false,
    );
    await loadItems();
  }
}
