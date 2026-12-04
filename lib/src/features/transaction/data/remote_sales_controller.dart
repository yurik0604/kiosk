import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/remote_sale.dart';
import 'sales_history_api.dart';

final _log = AppLogger.instance;

/// The "All sales" tab: this kiosk's sales as the backend holds them.
class RemoteSalesState {
  const RemoteSalesState({
    this.results = const [],
    this.nextCursor,
    this.hasMore = true,
    this.isLoading = false,
    this.error,
    this.query = '',
    this.byEpc = false,
  });

  final List<RemoteSale> results;
  final String? nextCursor;
  final bool hasMore;
  final bool isLoading;
  final String? error;
  final String query;
  final bool byEpc;

  bool get isEmpty => results.isEmpty;
  bool get isSearching => query.isNotEmpty;

  RemoteSalesState copyWith({
    List<RemoteSale>? results,
    String? nextCursor,
    bool clearCursor = false,
    bool? hasMore,
    bool? isLoading,
    String? error,
    bool clearError = false,
    String? query,
    bool? byEpc,
  }) => RemoteSalesState(
    results: results ?? this.results,
    nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
    hasMore: hasMore ?? this.hasMore,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
    query: query ?? this.query,
    byEpc: byEpc ?? this.byEpc,
  );
}

final remoteSalesControllerProvider =
    NotifierProvider<RemoteSalesController, RemoteSalesState>(
      RemoteSalesController.new,
    );

/// Pages through the backend's sales list ([SalesHistoryApi]): newest first,
/// filtered by the same search box as the kiosk's own list.
class RemoteSalesController extends Notifier<RemoteSalesState> {
  /// Answers to an older query are dropped when a newer one was asked since.
  int _generation = 0;

  @override
  RemoteSalesState build() => const RemoteSalesState();

  SalesHistoryApi get _api => ref.read(salesHistoryApiProvider);

  /// Loads the first page, or with [loadMore] the next one.
  Future<void> load({bool loadMore = false}) async {
    if (state.isLoading) return;
    if (loadMore && (!state.hasMore || state.nextCursor == null)) return;

    final generation = _generation;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final page = await _api.list(
        search: state.query,
        byEpc: state.byEpc,
        cursor: loadMore ? state.nextCursor : null,
      );
      if (generation != _generation) return;
      state = state.copyWith(
        results: loadMore ? [...state.results, ...page.items] : page.items,
        nextCursor: page.nextCursor,
        clearCursor: page.nextCursor == null,
        hasMore: page.nextCursor != null,
        isLoading: false,
      );
    } on SalesHistoryException catch (e) {
      if (generation != _generation) return;
      _log.w('Sales history: $e');
      state = state.copyWith(isLoading: false, error: e.message);
    }
  }

  Future<void> setQuery(String term) async {
    final normalized = term.trim();
    if (normalized == state.query) return;
    await _restart(state.copyWith(query: normalized));
  }

  Future<void> setByEpc(bool byEpc) async {
    if (byEpc == state.byEpc) return;
    await _restart(state.copyWith(byEpc: byEpc));
  }

  Future<void> refresh() => _restart(state);

  Future<void> _restart(RemoteSalesState from) {
    _generation++;
    state = RemoteSalesState(query: from.query, byEpc: from.byEpc);
    return load();
  }
}
