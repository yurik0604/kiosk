import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../objectbox.g.dart';
import '../../../core/database/object_box.dart';
import '../../catalog/data/catalog_repository.dart';
import '../domain/txn_outbox.dart';
import '../domain/txn_record.dart';
import '../domain/transaction_enums.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(objectBoxProvider));
});

/// A page of transactions plus the cursor for the next page — the transaction
/// browser's equivalent of `CatalogPaginationResult`.
class TxnPage {
  const TxnPage({
    required this.items,
    required this.hasMore,
    required this.nextCursor,
    required this.totalCount,
  });

  final List<TxnRecord> items;
  final bool hasMore;
  final int? nextCursor;
  final int totalCount;
}

/// Read/write access to persisted kiosk transactions and their outbox rows.
///
/// All lookups needed to "restore any operation" are here: by [uuid] (stable
/// idempotency key), by [receiptNumber] and [shopperPhone] (customer-facing),
/// and by EPC (via the child line items). Writes go through
/// [TransactionRecorder]; this class owns queries plus low-level persistence
/// helpers the recorder composes.
class TransactionRepository {
  TransactionRepository(this._box);

  final ObjectBox _box;

  ObjectBox get box => _box;

  // --- Lookups --------------------------------------------------------------

  TxnRecord? findByUuid(String uuid) {
    final q = _box.txnRecords.query(TxnRecord_.uuid.equals(uuid)).build();
    try {
      return q.findFirst();
    } finally {
      q.close();
    }
  }

  TxnRecord? findByReceiptNumber(String receiptNumber) {
    if (receiptNumber.isEmpty) return null; // unapproved attempts have none
    final q = _box.txnRecords
        .query(TxnRecord_.receiptNumber.equals(receiptNumber))
        .build();
    try {
      return q.findFirst();
    } finally {
      q.close();
    }
  }

  /// All transactions whose captured shopper phone equals [phone]. Newest first.
  List<TxnRecord> findByPhone(String phone) {
    final q = _box.txnRecords
        .query(TxnRecord_.shopperPhone.equals(phone))
        .order(TxnRecord_.createdAt, flags: Order.descending)
        .build();
    try {
      return q.find();
    } finally {
      q.close();
    }
  }

  /// All transactions that contain a line with the given [epc]. Resolves parent
  /// records via the line-item relation; de-duplicated and newest-first.
  List<TxnRecord> findByEpc(String epc) {
    final lineQ = _box.txnLineItems.query(TxnLineItem_.epc.equals(epc)).build();
    try {
      final lines = lineQ.find();
      final byId = <int, TxnRecord>{};
      for (final line in lines) {
        final rec = line.record.target;
        if (rec != null) byId[rec.id] = rec;
      }
      final result = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return result;
    } finally {
      lineQ.close();
    }
  }

  /// The most recent [limit] transactions, newest first — for the admin list.
  List<TxnRecord> recent({int limit = 100}) {
    final q = _box.txnRecords
        .query()
        .order(TxnRecord_.createdAt, flags: Order.descending)
        .build();
    q.limit = limit;
    try {
      return q.find();
    } finally {
      q.close();
    }
  }

  /// A page of transactions for the admin browser, newest first, with keyset
  /// (cursor) pagination on `id` and an optional [search] filter.
  ///
  /// Ordering is by `id` descending — ids are monotonic with creation, so this
  /// matches "newest first" while giving a stable cursor. [cursor] is the `id`
  /// of the last row from the previous page (null for page 1); the next page is
  /// everything with a smaller id.
  ///
  /// When [byEpc] is false (default) [search] matches the [TxnRecord.receiptNumber]
  /// OR [TxnRecord.shopperPhone] (case-insensitive substring) OR the start of
  /// [TxnRecord.uuid] (the short reference of an unapproved attempt). When [byEpc] is
  /// true it matches transactions containing a line item whose EPC contains the
  /// term. An empty/blank [search] lists all transactions.
  TxnPage page({
    int? cursor,
    int pageSize = 50,
    String search = '',
    bool byEpc = false,
  }) {
    final term = search.trim();

    // EPC search resolves parent record ids via the line-item relation, then
    // constrains the record query to that id set (kept uniform with the paging
    // path below so cursor/hasMore logic is shared).
    Set<int>? epcRecordIds;
    if (byEpc && term.isNotEmpty) {
      epcRecordIds = _recordIdsForEpc(term);
      if (epcRecordIds.isEmpty) {
        return const TxnPage(
          items: [],
          hasMore: false,
          nextCursor: null,
          totalCount: 0,
        );
      }
    }

    Condition<TxnRecord>? condition;
    if (cursor != null) {
      condition = TxnRecord_.id.lessThan(cursor);
    }
    if (!byEpc && term.isNotEmpty) {
      final byReceipt = TxnRecord_.receiptNumber.contains(
        term,
        caseSensitive: false,
      );
      final byPhone = TxnRecord_.shopperPhone.contains(
        term,
        caseSensitive: false,
      );
      // An attempt that was never approved has no receipt number: staff find
      // it by the short reference shown for it (the start of its uuid).
      final byUuid = TxnRecord_.uuid.startsWith(
        term.toLowerCase(),
        caseSensitive: false,
      );
      final searchCond = byReceipt | byPhone | byUuid;
      condition = condition == null ? searchCond : condition & searchCond;
    }
    if (epcRecordIds != null) {
      final idCond = TxnRecord_.id.oneOf(epcRecordIds.toList());
      condition = condition == null ? idCond : condition & idCond;
    }

    final builder = condition != null
        ? _box.txnRecords.query(condition)
        : _box.txnRecords.query();
    final query = (builder..order(TxnRecord_.id, flags: Order.descending))
        .build();
    try {
      query.limit = pageSize + 1;
      var items = query.find();
      final hasMore = items.length > pageSize;
      if (hasMore) items = items.take(pageSize).toList();

      return TxnPage(
        items: items,
        hasMore: hasMore,
        nextCursor: hasMore && items.isNotEmpty ? items.last.id : null,
        totalCount: _totalCountFor(
          term: term,
          byEpc: byEpc,
          epcRecordIds: epcRecordIds,
        ),
      );
    } finally {
      query.close();
    }
  }

  /// Total matches for the active filter (drives the "N result(s)" label).
  int _totalCountFor({
    required String term,
    required bool byEpc,
    Set<int>? epcRecordIds,
  }) {
    if (term.isEmpty) return _box.txnRecords.count();
    if (byEpc) return epcRecordIds?.length ?? 0;
    final q = _box.txnRecords
        .query(
          TxnRecord_.receiptNumber.contains(term, caseSensitive: false) |
              TxnRecord_.shopperPhone.contains(term, caseSensitive: false) |
              TxnRecord_.uuid.startsWith(
                term.toLowerCase(),
                caseSensitive: false,
              ),
        )
        .build();
    try {
      return q.count();
    } finally {
      q.close();
    }
  }

  /// Distinct parent-record ids for line items whose EPC contains [term].
  Set<int> _recordIdsForEpc(String term) {
    final lineQ = _box.txnLineItems
        .query(TxnLineItem_.epc.contains(term, caseSensitive: false))
        .build();
    try {
      final ids = <int>{};
      for (final line in lineQ.find()) {
        final rec = line.record.target;
        if (rec != null) ids.add(rec.id);
      }
      return ids;
    } finally {
      lineQ.close();
    }
  }

  int count() => _box.txnRecords.count();

  /// Payment attempts that never became a sale: nothing to send, kept on the
  /// kiosk for the audit trail only.
  static const List<TxnStatus> unsuccessfulAttempts = [
    TxnStatus.declined,
    TxnStatus.failed,
    TxnStatus.voided,
  ];

  static final Condition<TxnRecord> _isUnsuccessfulAttempt = TxnRecord_
      .statusIndex
      .oneOf([for (final s in unsuccessfulAttempts) s.index]);

  /// What the kiosk holds, split by whether it needs anything: [needsAction]
  /// are sales not sent yet, payments under way and payments waiting for staff;
  /// [attempts] are unsuccessful payment attempts kept for the audit trail.
  ({int needsAction, int attempts}) heldCounts() {
    final q = _box.txnRecords.query(_isUnsuccessfulAttempt).build();
    try {
      final attempts = q.count();
      return (
        needsAction: _box.txnRecords.count() - attempts,
        attempts: attempts,
      );
    } finally {
      q.close();
    }
  }

  /// Deletes unsuccessful payment attempts created before [before] — the audit
  /// window is over. An attempt whose sale report the backend hasn't confirmed
  /// yet (any outbox row not `synced`) stays. Returns how many were deleted.
  int deleteUnsuccessfulAttempts({required DateTime before}) {
    return _box.store.runInTransaction(TxMode.write, () {
      final q = _box.txnRecords
          .query(
            _isUnsuccessfulAttempt & TxnRecord_.createdAt.lessThanDate(before),
          )
          .build();
      final List<String> uuids;
      try {
        uuids = q.property(TxnRecord_.uuid).find();
      } finally {
        q.close();
      }
      var deleted = 0;
      for (final uuid in uuids) {
        if (_hasUnconfirmedOutbox(uuid)) continue;
        if (deleteSale(uuid)) deleted++;
      }
      return deleted;
    });
  }

  bool _hasUnconfirmedOutbox(String txnUuid) {
    final q = _box.txnOutbox
        .query(
          TxnOutbox_.txnUuid.equals(txnUuid) &
              TxnOutbox_.statusIndex.notEquals(OutboxStatus.synced.index),
        )
        .build();
    try {
      return q.count() > 0;
    } finally {
      q.close();
    }
  }

  // --- Writes ---------------------------------------------------------------

  /// Persists a record and its owned children (line items + payments) in one
  /// transaction. ObjectBox cascades the `ToMany` puts. Returns the id.
  int put(TxnRecord record) => _box.txnRecords.put(record);

  // --- Outbox ---------------------------------------------------------------

  /// Pending outbox rows (optionally for one [destination]), oldest first — the
  /// order a Phase-2 drain worker should process them.
  List<TxnOutbox> pendingOutbox({SyncDestination? destination}) {
    final condition = destination == null
        ? TxnOutbox_.statusIndex.equals(OutboxStatus.pending.index)
        : TxnOutbox_.statusIndex.equals(OutboxStatus.pending.index) &
              TxnOutbox_.destinationIndex.equals(destination.index);
    final q = _box.txnOutbox
        .query(condition)
        .order(TxnOutbox_.createdAt)
        .build();
    try {
      return q.find();
    } finally {
      q.close();
    }
  }

  /// Raw count of pending outbox ROWS (one per destination per transaction).
  int pendingOutboxCount() {
    final q = _box.txnOutbox
        .query(TxnOutbox_.statusIndex.equals(OutboxStatus.pending.index))
        .build();
    try {
      return q.count();
    } finally {
      q.close();
    }
  }

  /// Count of distinct TRANSACTIONS with at least one pending outbox row.
  ///
  /// Each transaction fans out to one outbox row per [SyncDestination], so the
  /// raw row count ([pendingOutboxCount]) over-reports at N× the transaction
  /// count (e.g. 2 rows for 1 sale with two destinations). The admin badge is
  /// about *transactions* not yet synced, so it dedupes by [TxnOutbox.txnUuid].
  int pendingTransactionCount() {
    final q = _box.txnOutbox
        .query(TxnOutbox_.statusIndex.equals(OutboxStatus.pending.index))
        .build();
    try {
      return q.property(TxnOutbox_.txnUuid).find().toSet().length;
    } finally {
      q.close();
    }
  }

  int putOutbox(TxnOutbox row) => _box.txnOutbox.put(row);

  /// Records left mid-payment by a previous run: [status] (pending = charge
  /// possibly in flight; approved = paid but never finished), created before
  /// [before] (so a sale started in this run is never touched). Oldest first.
  List<TxnRecord> interruptedPayments(TxnStatus status, DateTime before) {
    final q = _box.txnRecords
        .query(
          TxnRecord_.statusIndex.equals(status.index) &
              TxnRecord_.createdAt.lessThanDate(before),
        )
        .order(TxnRecord_.createdAt)
        .build();
    try {
      return q.find();
    } finally {
      q.close();
    }
  }

  TxnOutbox? outboxById(int id) => _box.txnOutbox.get(id);

  /// Removes the sale [txnUuid] from the kiosk: its record, items, payments and
  /// outbox rows. Called once the backend holds its final report — the backend
  /// is the system of record, the kiosk keeps only what it hasn't sent.
  /// Returns whether there was a record. Runs in one write transaction (joins
  /// the caller's, if any).
  bool deleteSale(String txnUuid) {
    return _box.store.runInTransaction(TxMode.write, () {
      final outbox = _box.txnOutbox
          .query(TxnOutbox_.txnUuid.equals(txnUuid))
          .build();
      try {
        _box.txnOutbox.removeMany(outbox.findIds());
      } finally {
        outbox.close();
      }
      final record = findByUuid(txnUuid);
      if (record == null) return false;
      _box.txnLineItems.removeMany(record.items.map((i) => i.id).toList());
      _box.txnPayments.removeMany(record.payments.map((p) => p.id).toList());
      _box.txnRecords.remove(record.id);
      return true;
    });
  }

  /// The outbox row syncing [txnUuid] to [destination], if any.
  TxnOutbox? outboxFor(String txnUuid, SyncDestination destination) {
    final q = _box.txnOutbox
        .query(
          TxnOutbox_.txnUuid.equals(txnUuid) &
              TxnOutbox_.destinationIndex.equals(destination.index),
        )
        .build();
    try {
      return q.findFirst();
    } finally {
      q.close();
    }
  }

  /// Pending rows for [destination] whose backoff has elapsed at [now], oldest
  /// first — what the drain worker sends next.
  List<TxnOutbox> dueOutbox(SyncDestination destination, DateTime now) =>
      pendingOutbox(destination: destination)
          .where(
            (r) => r.nextAttemptAt == null || !r.nextAttemptAt!.isAfter(now),
          )
          .toList(growable: false);

  /// Rows left `inflight` (the app died mid-send). Their outcome is unknown;
  /// the drain worker re-queues them and the ERP's idempotent sale reference
  /// makes the resend safe.
  List<TxnOutbox> inflightOutbox() {
    final q = _box.txnOutbox
        .query(TxnOutbox_.statusIndex.equals(OutboxStatus.inflight.index))
        .build();
    try {
      return q.find();
    } finally {
      q.close();
    }
  }
}
