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

  /// Sends [txnUuid]'s report now, ignoring its backoff (the checkout path).
  Future<SaleSyncOutcome> syncNow(String txnUuid) async {
    final row = _repo.outboxFor(txnUuid, SyncDestination.beServer);
    if (row == null) return const SaleSyncOutcome.skipped('no sale report');
    if (row.status != OutboxStatus.pending) {
      return SaleSyncOutcome.skipped('report is ${row.status.name}');
    }
    return _process(row);
  }

  /// Sends every due report, oldest first. Returns the number sent.
  ///
  /// The first failure that isn't about one sale alone (no network, server
  /// down, not signed in) ends the pass: every other report would fail the
  /// same way, each after a full timeout. Once the backend answers, the reports
  /// still waiting out a backoff from the outage are sent too ([retryAll]).
  Future<int> drainDue() async {
    var sent = await _drainPass();
    if (sent > 0 && _makeAllDue() > 0) sent += await _drainPass();
    return sent;
  }

  /// The network is back: sends every waiting report now, whatever its backoff.
  Future<int> retryAll() async {
    _makeAllDue();
    return drainDue();
  }

  Future<int> _drainPass() async {
    var sent = 0;
    for (final row in _repo.dueOutbox(SyncDestination.beServer, _now())) {
      final outcome = await _process(row);
      if (outcome.isSent) {
        sent++;
      } else if (outcome.error != null &&
          _lastFailure != SaleApiOutcome.rejected) {
        break; // not this sale's fault: the others would fail the same way
      }
    }
    return sent;
  }

  /// Clears the backoff of every waiting report. Returns how many waited.
  int _makeAllDue() {
    final waiting = _repo.box.store.runInTransaction(TxMode.write, () {
      final rows = _repo
          .pendingOutbox(destination: SyncDestination.beServer)
          .where((r) => r.nextAttemptAt != null)
          .toList(growable: false);
      for (final row in rows) {
        _repo.putOutbox(row..nextAttemptAt = null);
      }
      return rows.length;
    });
    if (waiting > 0) {
      _log.i('Sale sync: $waiting waiting report(s) made due now');
    }
    return waiting;
  }

  /// Deletes finished sales the backend already has — left on the kiosk by app
  /// versions that kept them. Call once at startup. Returns how many.
  int removeSyncedSales() {
    final uuids = _repo.box.txnOutbox
        .getAll()
        .where(
          (row) =>
              row.destination == SyncDestination.beServer &&
              row.status == OutboxStatus.synced,
        )
        .map((row) => row.txnUuid)
        .toList(growable: false);
    var removed = 0;
    for (final uuid in uuids) {
      if (_repo.findByUuid(uuid)?.status == TxnStatus.completed &&
          _repo.deleteSale(uuid)) {
        removed++;
      }
    }
    if (removed > 0) {
      _log.i('Sale sync: removed $removed sale(s) the backend already has');
    }
    return removed;
  }

  /// How long the kiosk keeps an unsuccessful payment attempt (declined,
  /// failed, voided) for the audit trail. They are never sent anywhere, so
  /// without a limit they would pile up for good.
  static const Duration attemptRetention = Duration(days: 30);

  /// Deletes unsuccessful payment attempts older than [attemptRetention].
  /// Returns how many.
  int removeOldAttempts() {
    final removed = _repo.deleteUnsuccessfulAttempts(
      before: _now().subtract(attemptRetention),
    );
    if (removed > 0) {
      _log.i(
        'Sale sync: removed $removed payment attempt(s) older than '
        '${attemptRetention.inDays} days',
      );
    }
    return removed;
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

  /// How the last failed send failed (null after a success).
  SaleApiOutcome? _lastFailure;

  Future<SaleSyncOutcome> _process(TxnOutbox candidate) async {
    if (!_claimed.add(candidate.id)) {
      return const SaleSyncOutcome.skipped('already in flight');
    }
    _lastFailure = null;
    try {
      // Re-read under the claim: a drain holds a list loaded earlier.
      final row = _repo.outboxById(candidate.id);
      if (row == null || row.status != OutboxStatus.pending) {
        return SaleSyncOutcome.skipped(
          'report is ${row?.status.name ?? 'gone'}',
        );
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
    final uuid = _repoUuid(rowId);
    var deleted = false;
    _repo.box.store.runInTransaction(TxMode.write, () {
      final row = _repo.outboxById(rowId);
      if (row == null) return;
      // A newer report (e.g. the sale completed) may have replaced the one we
      // sent while it was in flight: keep that one pending.
      final superseded = row.payloadJson != sentPayload;
      // The backend now holds the sale's final report: the kiosk no longer
      // needs it (staff see it from the backend's sales list).
      final record = _repo.findByUuid(row.txnUuid);
      if (!superseded && record?.status == TxnStatus.completed) {
        _repo.deleteSale(row.txnUuid);
        deleted = true;
        return;
      }
      row
        ..status = superseded ? OutboxStatus.pending : OutboxStatus.synced
        ..syncedAt = superseded ? null : now
        ..nextAttemptAt = null
        ..lastError = null;
      _repo.putOutbox(row);
      _applyRemoteStateInTxn(row.txnUuid, state, now);
    });
    _log.i(
      'Sale sync: delivered $uuid — ERP ${state.erpStatus.name}'
      '${deleted ? ' — removed from the kiosk' : ''}',
    );
  }

  String _repoUuid(int rowId) => _repo.outboxById(rowId)?.txnUuid ?? '#$rowId';

  void _applyRemoteState(String uuid, SaleRemoteState state) {
    _repo.box.store.runInTransaction(TxMode.write, () {
      _applyRemoteStateInTxn(uuid, state, _now());
    });
  }

  void _applyRemoteStateInTxn(
    String uuid,
    SaleRemoteState state,
    DateTime now,
  ) {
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
    _lastFailure = outcome;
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
}
