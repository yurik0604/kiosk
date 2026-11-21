import 'dart:convert';
import 'dart:math';

import '../../../../objectbox.g.dart';
import '../../../core/logging/app_logger.dart';
import '../../transaction/data/receipt_number_service.dart';
import '../../transaction/data/transaction_repository.dart';
import '../../transaction/domain/transaction_enums.dart';
import '../../transaction/domain/txn_outbox.dart';
import '../../transaction/domain/txn_record.dart';
import '../domain/erp_connector.dart';
import '../domain/erp_failure.dart';
import '../domain/erp_sync_status.dart';

final _log = AppLogger.instance;

/// Result of trying to post one sale to the ERP.
class ErpSyncOutcome {
  const ErpSyncOutcome._({this.documentNumber, this.error, this.skipped});

  const ErpSyncOutcome.posted(String documentNumber)
    : this._(documentNumber: documentNumber);
  const ErpSyncOutcome.failed(ErpException error) : this._(error: error);
  const ErpSyncOutcome.skipped(String reason) : this._(skipped: reason);

  /// The ERP document (invoice) number, when posted.
  final String? documentNumber;

  /// The failure, when the attempt failed (the row is re-queued or parked).
  final ErpException? error;

  /// Why nothing was sent (no row, ERP disabled, already in flight, …).
  final String? skipped;

  bool get isPosted => documentNumber != null;
}

/// Drains the ERP destination of the transactional outbox — at-least-once
/// delivery of paid sales to the ERP, made exactly-once on the ERP side by the
/// sale reference (`TxnRecord.erpReference`, OTECH `UniqueDocAsm`).
///
/// One class owns every send, whether triggered by the checkout (immediately
/// after card approval, to get the invoice number onto the receipt) or by the
/// background worker (retries with backoff). An in-memory claim set prevents
/// the two from sending the same row concurrently.
///
/// Row lifecycle: `pending` → `inflight` → `synced`, or back to `pending` with
/// a backoff (transient / config failures), or `failed` (the ERP rejected the
/// content — staff retry from the admin viewer).
class ErpSyncService {
  ErpSyncService({
    required TransactionRepository repository,
    required ErpConnector Function() connector,
    DateTime Function()? clock,
    Random? random,
  }) : _repo = repository,
       _connector = connector,
       _now = clock ?? DateTime.now,
       _random = random ?? Random();

  final TransactionRepository _repo;
  final ErpConnector Function() _connector;
  final DateTime Function() _now;
  final Random _random;

  final Set<int> _claimed = {};

  /// Bounded retries for the ERP invoice SMS.
  static const int maxInvoiceSmsAttempts = 5;

  static const Duration _baseBackoff = Duration(seconds: 30);
  static const Duration _maxBackoff = Duration(minutes: 30);

  /// Backoff while the ERP rejects the credentials: long, so a misconfigured
  /// kiosk doesn't hammer the ERP, but the queue drains on its own once
  /// `erp_config` is fixed.
  static const Duration configBackoff = Duration(minutes: 15);

  /// Posts [txnUuid]'s ERP row now, ignoring its backoff (the checkout path).
  Future<ErpSyncOutcome> syncTransaction(String txnUuid) async {
    final row = _repo.outboxFor(txnUuid, SyncDestination.erp);
    if (row == null) return const ErpSyncOutcome.skipped('no ERP outbox row');
    if (row.status == OutboxStatus.synced) {
      final record = _repo.findByUuid(txnUuid);
      return ErpSyncOutcome.posted(record?.invoiceNumber ?? '');
    }
    if (row.status != OutboxStatus.pending) {
      return ErpSyncOutcome.skipped('row is ${row.status.name}');
    }
    return _process(row);
  }

  /// Posts every due row (oldest first), then any owed invoice SMS. Returns
  /// the number of sales posted.
  Future<int> drainDue() async {
    if (!_connector().isEnabled) return 0;
    var posted = 0;
    for (final row in _repo.dueOutbox(SyncDestination.erp, _now())) {
      final outcome = await _process(row);
      if (outcome.isPosted) posted++;
      // A config failure will fail every row the same way — stop this pass.
      if (outcome.error?.kind == ErpFailureKind.config) break;
    }
    await _sendOwedInvoiceSms();
    return posted;
  }

  /// Re-queues rows left `inflight` by a crash. Call once at startup, before
  /// the first drain. Returns the number re-queued.
  int recoverInflight() {
    final rows = _repo
        .inflightOutbox()
        .where((r) => r.destination == SyncDestination.erp)
        .toList(growable: false);
    for (final row in rows) {
      row.status = OutboxStatus.pending;
      row.nextAttemptAt = null;
      _repo.putOutbox(row);
    }
    if (rows.isNotEmpty) {
      _log.w(
        'ERP sync: re-queued ${rows.length} in-flight row(s) after restart',
      );
    }
    return rows.length;
  }

  /// Staff retry from the admin viewer: rebuilds the payload from the record
  /// (picking up any `erp_config` fix) and makes the row due now. Returns false
  /// when there is nothing to retry.
  bool requeue(String txnUuid) {
    final record = _repo.findByUuid(txnUuid);
    if (record == null || record.erpStatus == ErpSyncStatus.posted) {
      return false;
    }
    if (record.approvedAt == null) return false; // never paid — nothing to post
    final connector = _connector();
    if (!connector.isEnabled) return false;

    final now = _now();
    var row = _repo.outboxFor(txnUuid, SyncDestination.erp);
    if (row?.status == OutboxStatus.inflight) return false;
    row ??= TxnOutbox(
      txnUuid: txnUuid,
      destinationIndex: SyncDestination.erp.index,
      createdAt: now,
    );

    if (record.erpReference == null) {
      final prefix = connector.referencePrefix;
      if (prefix == null) return false;
      // A sale recorded before the ERP was enabled — derive its reference from
      // its own receipt number (same day + per-day sequence).
      final seq = int.tryParse(record.receiptNumber.split('-').last);
      if (seq == null) return false;
      record.erpReference = ReceiptNumberService.erpReference(
        prefix: prefix,
        now: record.createdAt,
        seq: seq,
      );
    }

    String? error;
    try {
      row.payloadJson = jsonEncode(connector.buildSalePayload(record));
    } on ErpException catch (e) {
      error = e.message;
    }
    _repo.box.store.runInTransaction(TxMode.write, () {
      row!
        ..status = error == null ? OutboxStatus.pending : OutboxStatus.failed
        ..nextAttemptAt = null
        ..lastError = error;
      _repo.putOutbox(row);
      record
        ..erpStatus = error == null
            ? ErpSyncStatus.pending
            : ErpSyncStatus.failed
        ..erpLastError = error
        ..updatedAt = now;
      _repo.put(record);
    });
    return error == null;
  }

  /// Sends the ERP invoice SMS for [txnUuid] to [phone] if the sale is already
  /// posted. Returns true when sent now; false when the sale isn't posted yet
  /// (the drain sends it once posted, using the phone recorded at finalize) or
  /// the send failed (retried by the drain).
  Future<bool> sendInvoiceSms(String txnUuid, {required String phone}) async {
    final connector = _connector();
    if (!connector.isEnabled || !connector.canSendInvoiceSms) return false;
    final record = _repo.findByUuid(txnUuid);
    if (record == null ||
        record.erpStatus != ErpSyncStatus.posted ||
        record.invoiceNumber == null) {
      return false;
    }
    return _sendSms(connector, record, phone);
  }

  // --- Internals --------------------------------------------------------------

  Future<ErpSyncOutcome> _process(TxnOutbox candidate) async {
    if (!_claimed.add(candidate.id)) {
      return const ErpSyncOutcome.skipped('already in flight');
    }
    try {
      // Re-read under the claim: a drain pass holds a list loaded earlier, and
      // the checkout may have posted this row since.
      final row = _repo.outboxById(candidate.id);
      if (row == null || row.status != OutboxStatus.pending) {
        return ErpSyncOutcome.skipped('row is ${row?.status.name ?? 'gone'}');
      }
      final connector = _connector();
      if (!connector.isEnabled) {
        return const ErpSyncOutcome.skipped('ERP not enabled');
      }

      row
        ..status = OutboxStatus.inflight
        ..attemptCount += 1;
      _repo.putOutbox(row);

      final Map<String, dynamic> payload;
      try {
        payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      } catch (_) {
        return _fail(
          row.id,
          const ErpException(ErpFailureKind.data, 'corrupt outbox payload'),
        );
      }

      try {
        final docNumber = await connector.postSale(payload);
        _markPosted(row.id, docNumber);
        return ErpSyncOutcome.posted(docNumber);
      } on ErpException catch (e) {
        return _fail(row.id, e);
      } catch (e) {
        // Anything unexpected is treated as transient: the reference keeps the
        // resend safe, and the error is kept for the admin viewer.
        return _fail(row.id, ErpException(ErpFailureKind.transient, '$e'));
      }
    } finally {
      _claimed.remove(candidate.id);
    }
  }

  void _markPosted(int rowId, String docNumber) {
    final now = _now();
    _repo.box.store.runInTransaction(TxMode.write, () {
      // Re-read: the record may have advanced (e.g. finalized) while awaiting.
      final row = _repo.outboxById(rowId);
      if (row == null) return;
      row
        ..status = OutboxStatus.synced
        ..syncedAt = now
        ..lastError = null
        ..nextAttemptAt = null;
      _repo.putOutbox(row);
      final record = _repo.findByUuid(row.txnUuid);
      if (record != null) {
        record
          ..invoiceNumber = docNumber
          ..erpStatus = ErpSyncStatus.posted
          ..erpPostedAt = now
          ..erpLastError = null
          ..updatedAt = now;
        _repo.put(record);
      }
      _log.i('ERP sync: ${row.txnUuid} posted as document $docNumber');
    });
  }

  ErpSyncOutcome _fail(int rowId, ErpException error) {
    final now = _now();
    _repo.box.store.runInTransaction(TxMode.write, () {
      final row = _repo.outboxById(rowId);
      if (row == null) return;
      final record = _repo.findByUuid(row.txnUuid);
      if (error.isRetryable) {
        row
          ..status = OutboxStatus.pending
          ..nextAttemptAt = now.add(_backoffFor(row.attemptCount, error.kind))
          ..lastError = error.message;
      } else {
        row
          ..status = OutboxStatus.failed
          ..nextAttemptAt = null
          ..lastError = error.message;
      }
      _repo.putOutbox(row);
      if (record != null) {
        record
          ..erpStatus = error.isRetryable
              ? ErpSyncStatus.pending
              : ErpSyncStatus.failed
          ..erpLastError = error.message
          ..updatedAt = now;
        _repo.put(record);
      }
      _log.w(
        'ERP sync: ${row.txnUuid} attempt ${row.attemptCount} '
        '${error.kind.name}: ${error.message}'
        '${error.isRetryable ? ' — retry at ${row.nextAttemptAt}' : ' — parked'}',
      );
    });
    return ErpSyncOutcome.failed(error);
  }

  /// Exponential backoff with ±20% jitter, capped; a fixed long wait for
  /// config errors.
  Duration _backoffFor(int attempt, ErpFailureKind kind) {
    if (kind == ErpFailureKind.config) return configBackoff;
    final exp = _baseBackoff * pow(2, (attempt - 1).clamp(0, 16)).toInt();
    final capped = exp > _maxBackoff ? _maxBackoff : exp;
    final jitter = 0.8 + _random.nextDouble() * 0.4;
    return capped * jitter;
  }

  Future<void> _sendOwedInvoiceSms() async {
    final connector = _connector();
    if (!connector.canSendInvoiceSms) return;
    for (final record in _repo.invoiceSmsOwed(
      maxAttempts: maxInvoiceSmsAttempts,
    )) {
      final phone = record.shopperPhone;
      if (phone == null || record.invoiceNumber == null) continue;
      await _sendSms(connector, record, phone);
    }
  }

  Future<bool> _sendSms(
    ErpConnector connector,
    TxnRecord record,
    String phone,
  ) async {
    final uuid = record.uuid;
    try {
      await connector.sendInvoiceSms(
        documentNumber: record.invoiceNumber!,
        phone: phone,
      );
      _updateRecord(uuid, (r) => r.erpInvoiceSmsSentAt = _now());
      _log.i('ERP sync: invoice SMS sent for $uuid');
      return true;
    } catch (e) {
      _updateRecord(uuid, (r) => r.erpInvoiceSmsAttempts += 1);
      _log.w('ERP sync: invoice SMS for $uuid failed: $e');
      return false;
    }
  }

  void _updateRecord(String uuid, void Function(TxnRecord r) change) {
    _repo.box.store.runInTransaction(TxMode.write, () {
      final record = _repo.findByUuid(uuid);
      if (record == null) return;
      change(record);
      record.updatedAt = _now();
      _repo.put(record);
    });
  }
}
