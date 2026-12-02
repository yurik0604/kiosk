import 'dart:convert';
import 'dart:math';

import '../../../../objectbox.g.dart';
import '../../../core/logging/app_logger.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../domain/transaction_enums.dart';
import '../domain/txn_outbox.dart';
import '../domain/txn_record.dart';
import 'sale_api.dart';
import 'sale_payload.dart';
import 'transaction_repository.dart';

final _log = AppLogger.instance;

/// Result of trying to report one sale to the backend.
class SaleSyncOutcome {
  const SaleSyncOutcome._({
    this.state,
    this.error,
    this.skipped,
    this.canRetry = false,
  });

  const SaleSyncOutcome.sent(SaleRemoteState state) : this._(state: state);
  const SaleSyncOutcome.failed(String error, {bool canRetry = false})
    : this._(error: error, canRetry: canRetry);
  const SaleSyncOutcome.skipped(String reason) : this._(skipped: reason);

  /// The backend's state of the sale after the report, when it was delivered.
  final SaleRemoteState? state;
  final String? error;
  final String? skipped;

  /// The failure was the connection or the server, not this sale.
  final bool canRetry;

  bool get isSent => state != null;

  /// The ERP invoice number, if the backend already has it.
  String? get invoiceNumber =>
      state?.erpStatus == ErpSyncStatus.posted ? state?.invoiceNumber : null;
}

/// Delivers the kiosk's sales to the backend — the system of record, which
/// tells the group's ERP about them.
///
/// Drains the `beServer` destination of the transactional outbox: one row per
/// sale holding its LATEST report (re-armed when the sale completes). Delivery
/// is at-least-once and the backend upserts by the sale uuid, so a resend after
/// an unknown outcome is always safe. An in-memory claim set keeps the checkout
/// (sending right after approval) and the background worker from sending the
/// same row concurrently.
///
/// Row lifecycle: `pending` → `inflight` → `synced`; back to `pending` with a
/// backoff on transient / config failures; `failed` when the backend refuses
/// the report (validation / conflict) — kept for staff, never resent blindly.
class SaleSyncService {
  SaleSyncService({
    required TransactionRepository repository,
    required SaleApi Function() api,
    bool Function(TxnRecord record)? belongsHere,
    DateTime Function()? clock,
    Random? random,
  }) : _repo = repository,
       _api = api,
       _belongsHere = belongsHere ?? _always,
       _now = clock ?? DateTime.now,
       _random = random ?? Random();

  final TransactionRepository _repo;
  static bool _always(TxnRecord _) => true;

  final SaleApi Function() _api;

  /// Whether a sale was made by the kiosk this device is now. The backend
  /// records a report under the kiosk that sends it, so a sale of another kiosk
  /// (the device was reassigned) waits until that kiosk is back.
  final bool Function(TxnRecord record) _belongsHere;
  final DateTime Function() _now;
  final Random _random;

  final Set<int> _claimed = {};

  static const Duration _baseBackoff = Duration(seconds: 30);
  static const Duration _maxBackoff = Duration(minutes: 30);

  /// Wait between attempts while the device can't authenticate / has no kiosk.
  static const Duration configBackoff = Duration(minutes: 15);

  /// How far back the worker refreshes the ERP state of delivered sales.
  static const Duration refreshWindow = Duration(days: 7);

  /// Checkout waits at most this long for the ERP invoice number.
  static const Duration checkoutBudget = Duration(seconds: 10);

  /// How often checkout asks for it.
  static const Duration checkoutPollInterval = Duration(seconds: 1);

  /// Sends [txnUuid]'s report now, ignoring its backoff (the checkout path).
  Future<SaleSyncOutcome> syncNow(String txnUuid) async {
    final row = _repo.outboxFor(txnUuid, SyncDestination.beServer);
    if (row == null) return const SaleSyncOutcome.skipped('no sale report');
    if (row.status != OutboxStatus.pending) {
      return SaleSyncOutcome.skipped('report is ${row.status.name}');
    }
    return _process(row);
  }

  /// Sends [txnUuid]'s report, then asks the backend for the ERP outcome until
  /// it is settled or [budget] is over — so the receipt can carry the invoice
  /// number. Running out of time loses nothing: the report keeps its place in
  /// the outbox, and the worker keeps asking for the ERP outcome.
  Future<SaleSyncOutcome> syncAndAwaitInvoice(
    String txnUuid, {
    Duration budget = checkoutBudget,
    Duration interval = checkoutPollInterval,
  }) {
    var expired = false;

    Future<SaleSyncOutcome> run() async {
      var outcome = await syncNow(txnUuid);
      // A report the worker is sending (or has sent) is skipped here: its ERP
      // outcome can still be asked for.
      bool awaiting() =>
          outcome.state?.erpStatus == ErpSyncStatus.pending ||
          (outcome.skipped != null && _isOnItsWay(txnUuid));
      while (!expired && awaiting()) {
        await Future<void>.delayed(interval);
        if (expired) break;
        final next = await refreshStatus(txnUuid);
        if (next.isSent) outcome = next;
      }
      return outcome;
    }

    return run().timeout(
      budget,
      onTimeout: () {
        expired = true;
        return const SaleSyncOutcome.skipped('no ERP outcome in time');
      },
    );
  }

  bool _isOnItsWay(String txnUuid) {
    final status = _repo.outboxFor(txnUuid, SyncDestination.beServer)?.status;
    return status == OutboxStatus.inflight || status == OutboxStatus.synced;
  }

  /// Sends every due report (oldest first), then refreshes the ERP state of
  /// delivered sales still awaiting it. Returns the number of reports sent.
  Future<int> drainDue() async {
    var sent = 0;
    for (final row in _repo.dueOutbox(SyncDestination.beServer, _now())) {
      final outcome = await _process(row);
      if (outcome.isSent) {
        sent++;
      } else if (outcome.error != null && _lastWasConfig) {
        break; // every row would fail the same way
      }
    }
    await _refreshAwaitingErp();
    return sent;
  }

  /// Re-queues reports left `inflight` by a crash. Call once at startup.
  int recoverInflight() {
    final rows = _repo
        .inflightOutbox()
        .where((r) => r.destination == SyncDestination.beServer)
        .toList(growable: false);
    for (final row in rows) {
      row
        ..status = OutboxStatus.pending
        ..nextAttemptAt = null;
      _repo.putOutbox(row);
    }
    if (rows.isNotEmpty) {
      _log.w('Sale sync: re-queued ${rows.length} in-flight report(s)');
    }
    return rows.length;
  }

  /// Parks what earlier app versions left queued: reports in the format before
  /// [SalePayload], and direct-to-ERP rows. Those versions could only charge the
  /// simulated terminal, so sending them on their own could invoice sales that
  /// never took money. Staff can still send one from the transaction viewer,
  /// which rebuilds its report. Idempotent; call at startup, after
  /// [recoverInflight]. Returns the number parked.
  int parkLegacyRows() {
    var parked = 0;
    for (final row in _repo.pendingOutbox(
      destination: SyncDestination.beServer,
    )) {
      if (SalePayload.isCurrent(row.payloadJson)) continue;
      _park(row);
      parked++;
    }
    final erpRows = _repo
        .pendingOutbox(destination: SyncDestination.erp)
        .followedBy(
          _repo.inflightOutbox().where(
            (r) => r.destination == SyncDestination.erp,
          ),
        )
        .toList(growable: false);
    for (final row in erpRows) {
      _park(row);
      parked++;
    }
    if (parked > 0) {
      _log.w('Sale sync: parked $parked row(s) of an earlier app version');
    }
    return parked;
  }

  void _park(TxnOutbox row) {
    row
      ..status = OutboxStatus.failed
      ..nextAttemptAt = null
      ..lastError = SalePayload.legacyNote;
    _repo.putOutbox(row);
  }

  /// Staff resend from the admin viewer: rebuilds the report from the record
  /// and makes it due now. False for a sale that was never paid, or that an
  /// earlier app version already posted to the ERP itself (reporting it would
  /// invoice it again).
  bool requeue(String txnUuid) {
    final record = _repo.findByUuid(txnUuid);
    if (record == null || record.approvedAt == null) return false;
    if (record.status != TxnStatus.approved &&
        record.status != TxnStatus.completed) {
      return false;
    }
    if (_repo.outboxFor(txnUuid, SyncDestination.erp)?.status ==
        OutboxStatus.synced) {
      return false;
    }
    final row =
        _repo.outboxFor(txnUuid, SyncDestination.beServer) ??
        TxnOutbox(
          txnUuid: txnUuid,
          destinationIndex: SyncDestination.beServer.index,
          createdAt: _now(),
        );
    if (row.status == OutboxStatus.inflight) return false;
    row
      ..payloadJson = jsonEncode(SalePayload.build(record))
      ..status = OutboxStatus.pending
      ..nextAttemptAt = null
      ..lastError = null;
    _repo.putOutbox(row);
    return true;
  }

  /// Asks the backend for the sale's current ERP state and stores it.
  Future<SaleSyncOutcome> refreshStatus(String txnUuid) async {
    final result = await _api().status(txnUuid);
    if (!result.isOk || result.state == null) {
      return SaleSyncOutcome.failed(
        result.message ?? result.outcome.name,
        canRetry: result.outcome == SaleApiOutcome.transient,
      );
    }
    _applyRemoteState(txnUuid, result.state!);
    return SaleSyncOutcome.sent(result.state!);
  }

  // --- Internals --------------------------------------------------------------

  bool _lastWasConfig = false;

  Future<SaleSyncOutcome> _process(TxnOutbox candidate) async {
    if (!_claimed.add(candidate.id)) {
      return const SaleSyncOutcome.skipped('already in flight');
    }
    _lastWasConfig = false;
    try {
      // Re-read under the claim: a drain holds a list loaded earlier.
      final row = _repo.outboxById(candidate.id);
      if (row == null || row.status != OutboxStatus.pending) {
        return SaleSyncOutcome.skipped('report is ${row?.status.name ?? 'gone'}');
      }
      final record = _repo.findByUuid(row.txnUuid);
      if (record != null && !_belongsHere(record)) {
        return const SaleSyncOutcome.skipped('sale of another kiosk');
      }
      row
        ..status = OutboxStatus.inflight
        ..attemptCount += 1;
      _repo.putOutbox(row);
      final sentPayload = row.payloadJson;

      final Map<String, dynamic> payload;
      try {
        payload = jsonDecode(sentPayload) as Map<String, dynamic>;
      } catch (_) {
        return _fail(row.id, SaleApiOutcome.rejected, 'corrupt sale report');
      }

      final SaleApiResult result;
      try {
        result = await _api().report(payload);
      } catch (e) {
        return _fail(row.id, SaleApiOutcome.transient, '$e');
      }
      if (!result.isOk || result.state == null) {
        return _fail(
          row.id,
          result.outcome,
          result.message ?? result.outcome.name,
        );
      }
      _markDelivered(row.id, sentPayload, result.state!);
      return SaleSyncOutcome.sent(result.state!);
    } finally {
      _claimed.remove(candidate.id);
    }
  }

  void _markDelivered(int rowId, String sentPayload, SaleRemoteState state) {
    final now = _now();
    _repo.box.store.runInTransaction(TxMode.write, () {
      final row = _repo.outboxById(rowId);
      if (row == null) return;
      // A newer report (e.g. the sale completed) may have replaced the one we
      // sent while it was in flight: keep that one pending.
      final superseded = row.payloadJson != sentPayload;
      row
        ..status = superseded ? OutboxStatus.pending : OutboxStatus.synced
        ..syncedAt = superseded ? null : now
        ..nextAttemptAt = null
        ..lastError = null;
      _repo.putOutbox(row);
      _applyRemoteStateInTxn(row.txnUuid, state, now);
    });
    _log.i(
      'Sale sync: delivered ${_repoUuid(rowId)} — ERP ${state.erpStatus.name}'
      '${state.invoiceNumber == null ? '' : ' ${state.invoiceNumber}'}',
    );
  }

  String _repoUuid(int rowId) => _repo.outboxById(rowId)?.txnUuid ?? '#$rowId';

  void _applyRemoteState(String uuid, SaleRemoteState state) {
    _repo.box.store.runInTransaction(TxMode.write, () {
      _applyRemoteStateInTxn(uuid, state, _now());
    });
  }

  void _applyRemoteStateInTxn(String uuid, SaleRemoteState state, DateTime now) {
    final record = _repo.findByUuid(uuid);
    if (record == null) return;
    record
      ..erpStatus = state.erpStatus
      ..erpLastError = state.erpStatus == ErpSyncStatus.posted
          ? null
          : state.erpLastError
      ..erpPostedAt = state.erpPostedAt ?? record.erpPostedAt
      ..updatedAt = now;
    if (state.erpStatus == ErpSyncStatus.posted &&
        state.invoiceNumber != null) {
      record.invoiceNumber = state.invoiceNumber;
    }
    _repo.put(record);
  }

  SaleSyncOutcome _fail(int rowId, SaleApiOutcome outcome, String error) {
    final now = _now();
    _lastWasConfig = outcome == SaleApiOutcome.config;
    _repo.box.store.runInTransaction(TxMode.write, () {
      final row = _repo.outboxById(rowId);
      if (row == null) return;
      if (outcome == SaleApiOutcome.rejected) {
        row
          ..status = OutboxStatus.failed
          ..nextAttemptAt = null;
      } else {
        row
          ..status = OutboxStatus.pending
          ..nextAttemptAt = now.add(
            outcome == SaleApiOutcome.config
                ? configBackoff
                : _backoff(row.attemptCount),
          );
      }
      row.lastError = error;
      _repo.putOutbox(row);
      _log.w(
        'Sale sync: ${row.txnUuid} attempt ${row.attemptCount} '
        '${outcome.name}: $error'
        '${row.status == OutboxStatus.failed ? ' — parked' : ' — retry at ${row.nextAttemptAt}'}',
      );
    });
    return SaleSyncOutcome.failed(error);
  }

  Duration _backoff(int attempt) {
    final exp = _baseBackoff * pow(2, (attempt - 1).clamp(0, 16)).toInt();
    final capped = exp > _maxBackoff ? _maxBackoff : exp;
    return capped * (0.8 + _random.nextDouble() * 0.4);
  }

  /// Delivered sales still waiting for their ERP post: ask the backend.
  Future<void> _refreshAwaitingErp() async {
    final since = _now().subtract(refreshWindow);
    for (final TxnRecord record in _repo.awaitingErp(since: since)) {
      final row = _repo.outboxFor(record.uuid, SyncDestination.beServer);
      if (row?.status != OutboxStatus.synced) continue; // not delivered yet
      if (!_belongsHere(record)) continue;
      final outcome = await refreshStatus(record.uuid);
      // Backend unreachable: try next pass. A problem with this sale alone (the
      // backend doesn't know it) must not hold up the others.
      if (!outcome.isSent && outcome.canRetry) break;
    }
  }
}
