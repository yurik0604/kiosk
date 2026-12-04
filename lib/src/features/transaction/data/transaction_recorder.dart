import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../../../objectbox.g.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../domain/transaction_enums.dart';
import '../domain/txn_line_item.dart';
import '../domain/txn_outbox.dart';
import '../domain/txn_payment.dart';
import '../domain/txn_record.dart';
import '../domain/txn_snapshot.dart';
import 'receipt_number_service.dart';
import 'sale_payload.dart';
import 'transaction_repository.dart';
import 'uuid_generator.dart';

final Logger _log = Logger(
  printer: SimplePrinter(printTime: true, colors: false),
);

/// Current schema version of the persisted transaction record shape. Bump when
/// the meaning of stored fields changes; stored on each record for forward
/// compatibility of the sync payload.
const int kTxnSchemaVersion = 1;

/// Tolerance (in currency minor units, as a double) for the balance-equation
/// reconciliation check — guards against floating-point noise.
const double _balanceEpsilon = 0.005;

final transactionRecorderProvider = Provider<TransactionRecorder>((ref) {
  return TransactionRecorder(
    repository: ref.watch(transactionRepositoryProvider),
    receiptNumbers: ref.watch(receiptNumberServiceProvider),
  );
});

/// Owns the durable write path for a kiosk transaction, following the
/// offline-first "write-ahead, then advance the state machine" pattern:
///
///   1. [begin] — the instant payment starts, persist a `pending` record
///      (write-ahead). A crash/power-loss after this leaves a recoverable row.
///   2. [markApproved] — on a successful terminal result, attach the payment
///      tender(s), move to `approved` and — in the SAME transaction — queue
///      the sale report for the backend (the system of record, which posts it
///      to the group's ERP). This atomicity is the whole point of the
///      transactional-outbox pattern: the intent to report a paid sale can
///      never be lost relative to the persisted sale.
///   3. [finalize] — after receipt delivery, run the balance-equation check,
///      set `completed`, and re-queue the report with the final state.
///   4. [markFailed] — declined/errored attempts are recorded too (for audit).
///
/// The recorder takes plain snapshots (not Riverpod reads) so it is
/// deterministic and unit-testable; a controller layer adapts live providers.
class TransactionRecorder {
  TransactionRecorder({
    required TransactionRepository repository,
    required ReceiptNumberService receiptNumbers,
    UuidGenerator? uuidGenerator,
  }) : _repo = repository,
       _receiptNumbers = receiptNumbers,
       _uuid = uuidGenerator ?? UuidGenerator();

  final TransactionRepository _repo;
  final ReceiptNumberService _receiptNumbers;
  final UuidGenerator _uuid;

  /// Write-ahead: persists a `pending` record and returns its uuid, which the
  /// caller keeps as the handle for [markApproved] / [finalize] / [markFailed].
  ///
  /// [now] is injected so the session-duration math is deterministic and
  /// testable.
  String begin({
    required TxnContextSnapshot context,
    required List<TxnLineSnapshot> lines,
    required TxnTotalsSnapshot totals,
    required DateTime sessionStartedAt,
    required DateTime now,
  }) {
    final uuid = _uuid.v4();

    final record = TxnRecord(
      uuid: uuid,
      // Issued at approval (markApproved): an attempt that is declined or
      // cancelled never takes a number, so the series has no gaps.
      receiptNumber: '',
      // The charge is sent to the terminal with this reference, so an
      // interrupted charge can be looked up / voided later.
      terminalReference: uuid,
      invoiceNumber: null,
      kioskId: context.kioskId,
      kioskSlug: context.kioskSlug,
      kioskName: context.kioskName,
      storeLocationId: context.storeLocationId,
      storeLocationLabel: context.storeLocationLabel,
      groupId: context.groupId,
      tenantId: context.tenantId,
      tenantSlug: context.tenantSlug,
      operatorUserId: context.operatorUserId,
      sessionStartedAt: sessionStartedAt,
      createdAt: now,
      updatedAt: now,
      isAnonymous: context.isAnonymous,
      memberId: context.memberId,
      memberFullName: context.memberFullName,
      memberTier: context.memberTier,
      memberDiscountPct: context.memberDiscountPct,
      shopperPhone: context.shopperPhone,
      piiConsent: context.piiConsent,
      phoneCaptureSourceIndex: context.phoneCaptureSource.index,
      currencyCode: context.currencyCode,
      subtotal: totals.subtotal,
      memberDiscountAmount: totals.memberDiscountAmount,
      taxTotal: totals.taxTotal,
      grandTotal: totals.grandTotal,
      amountTendered: 0,
      statusIndex: TxnStatus.pending.index,
      receiptDeliveryIndex: TxnReceiptDelivery.none.index,
      schemaVersion: kTxnSchemaVersion,
      appVersion: context.appVersion,
    );

    record.items.addAll(lines.map(_lineFromSnapshot));

    _repo.put(record);
    _log.i(
      'Txn $uuid: begin — pending, '
      '${lines.length} lines, total ${totals.grandTotal}',
    );
    return uuid;
  }

  /// Attaches the terminal result(s), advances to `approved` and — in the SAME
  /// write transaction — enqueues the sale report for the backend.
  ///
  /// The money has been taken at this point, so the intent to report the sale
  /// must be durable from this exact moment: a crash before the receipt step
  /// can't lose it. The backend is the system of record for sales and posts
  /// them to the group's ERP; [erpExpected] (the group has a sale integration)
  /// marks the record as awaiting the ERP until the backend reports otherwise.
  /// No-op with a warning if the record can't be found.
  void markApproved({
    required String uuid,
    required List<TxnPaymentSnapshot> payments,
    required DateTime now,
    bool erpExpected = false,
  }) {
    final record = _repo.findByUuid(uuid);
    if (record == null) {
      _log.w('Txn $uuid: markApproved — record not found');
      return;
    }
    if (record.status != TxnStatus.pending) {
      _log.w('Txn $uuid: markApproved — unexpected status ${record.status}');
    }

    record.payments.clear();
    record.payments.addAll(payments.map((p) => _paymentFromSnapshot(p, now)));
    record.amountTendered = payments
        .where((p) => p.approved)
        .fold(0.0, (sum, p) => sum + p.amount);
    record.status = TxnStatus.approved;
    record.approvedAt = now;
    record.updatedAt = now;
    if (erpExpected) record.erpStatus = ErpSyncStatus.pending;

    _repo.box.store.runInTransaction(TxMode.write, () {
      // The receipt number is taken in the same save as the approval: a crash
      // can't leave an approved sale without one, or burn a number for nothing.
      if (record.receiptNumber.isEmpty) {
        record.receiptNumber = _receiptNumbers.next(kioskId: record.kioskId);
      }
      _repo.put(record);
      _armSaleReport(record, now);
    });
    _log.i(
      'Txn $uuid (${record.receiptNumber}): approved — tendered ${record.amountTendered}; '
      'sale report queued${erpExpected ? ' (ERP expected)' : ''}',
    );
  }

  /// Puts the record's latest sale report in its backend outbox row (creating
  /// the row on first use) and makes it due now. One row per sale: a later
  /// report replaces an unsent earlier one, and the backend upserts by uuid.
  ///
  /// A sale begun by an earlier app version (no terminal reference) is parked
  /// for staff instead: see [SalePayload.legacyNote].
  void _armSaleReport(TxnRecord record, DateTime now) {
    final payload = jsonEncode(SalePayload.build(record));
    final row =
        _repo.outboxFor(record.uuid, SyncDestination.beServer) ??
        TxnOutbox(
          txnUuid: record.uuid,
          destinationIndex: SyncDestination.beServer.index,
          createdAt: now,
        );
    final legacy = record.terminalReference == null;
    row
      ..payloadJson = payload
      ..status = legacy ? OutboxStatus.failed : OutboxStatus.pending
      ..nextAttemptAt = null
      ..lastError = legacy ? SalePayload.legacyNote : null;
    _repo.putOutbox(row);
  }

  /// Finalizes: validates the balance equation, marks `completed`, and
  /// re-queues the sale report with the final state in the same transaction.
  /// Returns the completed record, or null if it couldn't be found.
  TxnRecord? finalize({
    required String uuid,
    required TxnReceiptSnapshot receipt,
    required DateTime now,
  }) {
    final record = _repo.findByUuid(uuid);
    if (record == null) {
      _log.w('Txn $uuid: finalize — record not found');
      return null;
    }

    record.receiptDelivery = receipt.delivery;
    record.exchangeSlipPrinted = receipt.exchangeSlipPrinted;
    if (receipt.invoiceNumber != null) {
      record.invoiceNumber = receipt.invoiceNumber;
    }
    final smsPhone = receipt.smsPhone?.trim();
    if (receipt.delivery == TxnReceiptDelivery.sms &&
        smsPhone != null &&
        smsPhone.isNotEmpty &&
        smsPhone != record.shopperPhone) {
      // Entered (or changed) at the delivery step — this is the number the
      // receipt went to, and the one a deferred ERP invoice SMS must use.
      record.shopperPhone = smsPhone;
      record.phoneCaptureSource = PhoneCaptureSource.enteredForReceipt;
      record.piiConsent = true;
    }
    record.status = TxnStatus.completed;
    record.completedAt = now;
    record.sessionEndedAt = now;
    record.sessionDurationMs = now
        .difference(record.sessionStartedAt)
        .inMilliseconds;
    record.updatedAt = now;

    _validateBalance(record);

    // Atomic with the completed record: the updated report (status, receipt
    // delivery, SMS phone) replaces the queued one, so the backend learns how
    // the sale ended — e.g. to send the ERP invoice SMS.
    _repo.box.store.runInTransaction(TxMode.write, () {
      _repo.put(record);
      _armSaleReport(record, now);
    });

    _log.i(
      'Txn $uuid (${record.receiptNumber}): completed — sale report re-queued',
    );
    return record;
  }

  /// Records a declined/errored payment attempt for audit. Does not enqueue
  /// outbox rows (nothing to sync as a sale).
  void markFailed({
    required String uuid,
    required String reason,
    required DateTime now,
    List<TxnPaymentSnapshot> payments = const [],
  }) {
    final record = _repo.findByUuid(uuid);
    if (record == null) {
      _log.w('Txn $uuid: markFailed — record not found');
      return;
    }
    if (payments.isNotEmpty) {
      record.payments.clear();
      record.payments.addAll(payments.map((p) => _paymentFromSnapshot(p, now)));
    }
    record.status = TxnStatus.failed;
    record.statusReason = reason;
    record.sessionEndedAt = now;
    record.updatedAt = now;
    _repo.put(record);
    _log.i('Txn $uuid: failed — $reason');
  }

  /// The payment outcome couldn't be resolved (or an unwanted charge couldn't
  /// be voided): park the record for staff with [reason]. Any terminal data
  /// learned so far is attached as [payments].
  void markReviewRequired({
    required String uuid,
    required String reason,
    required DateTime now,
    List<TxnPaymentSnapshot> payments = const [],
  }) {
    final record = _repo.findByUuid(uuid);
    if (record == null) {
      _log.w('Txn $uuid: markReviewRequired — record not found');
      return;
    }
    if (payments.isNotEmpty) {
      record.payments.clear();
      record.payments.addAll(payments.map((p) => _paymentFromSnapshot(p, now)));
    }
    record.status = TxnStatus.reviewRequired;
    record.statusReason = reason;
    record.sessionEndedAt ??= now;
    record.updatedAt = now;
    _repo.put(record);
    _log.w('Txn $uuid: REVIEW REQUIRED — $reason');
  }

  /// An approved charge whose sale never completed was reversed on the
  /// terminal. [payments] carries the (reversed) charge for the audit trail.
  void markVoided({
    required String uuid,
    required String reason,
    required DateTime now,
    List<TxnPaymentSnapshot> payments = const [],
  }) {
    final record = _repo.findByUuid(uuid);
    if (record == null) {
      _log.w('Txn $uuid: markVoided — record not found');
      return;
    }
    if (payments.isNotEmpty) {
      record.payments.clear();
      record.payments.addAll(payments.map((p) => _paymentFromSnapshot(p, now)));
    }
    record.status = TxnStatus.voided;
    record.statusReason = reason;
    record.amountTendered = 0;
    record.sessionEndedAt ??= now;
    record.updatedAt = now;
    _repo.put(record);
    _log.w('Txn $uuid: voided — $reason');
  }

  /// Counts a recovery attempt that couldn't reach the terminal; returns the
  /// new count.
  int noteRecoveryAttempt(String uuid, DateTime now) {
    final record = _repo.findByUuid(uuid);
    if (record == null) return 0;
    record.recoveryAttempts += 1;
    record.updatedAt = now;
    _repo.put(record);
    return record.recoveryAttempts;
  }

  // --- Balance-equation reconciliation --------------------------------------

  /// POS reconciliation invariant (cf. Oracle ReSA): the sum of approved
  /// tenders must equal the grand total. A mismatch doesn't block completion —
  /// the sale already happened — but it is logged loudly for investigation, and
  /// surfaced via [statusReason] so the admin viewer can flag it.
  void _validateBalance(TxnRecord record) {
    final delta = (record.amountTendered - record.grandTotal).abs();
    if (delta > _balanceEpsilon) {
      final msg =
          'balance mismatch: tendered ${record.amountTendered} != '
          'total ${record.grandTotal} (Δ$delta)';
      _log.w('Txn ${record.uuid}: $msg');
      record.statusReason = msg;
    }
  }

  // --- Mappers --------------------------------------------------------------

  TxnLineItem _lineFromSnapshot(TxnLineSnapshot s) => TxnLineItem(
    epc: s.epc,
    barcode: s.barcode,
    catalogId: s.catalogId,
    productName: s.productName,
    model: s.model,
    variantLabel: s.variantLabel,
    attrsJson: s.attrsJson,
    erpItemCode: s.erpCodes?.itemCode ?? '',
    erpColorCode: s.erpCodes?.colorCode ?? '',
    erpColorDesc: s.erpCodes?.colorDesc ?? '',
    erpSizeCode: s.erpCodes?.sizeCode ?? '',
    erpSizeDesc: s.erpCodes?.sizeDesc ?? '',
    quantity: s.quantity,
    unitPrice: s.unitPrice,
    lineDiscount: s.lineDiscount,
    lineTax: s.lineTax,
    lineTotal: s.lineTotal,
  );

  TxnPayment _paymentFromSnapshot(TxnPaymentSnapshot s, DateTime now) =>
      TxnPayment(
        methodIndex: s.method.index,
        amount: s.amount,
        currencyCode: s.currencyCode,
        approved: s.approved,
        resultReason: s.resultReason,
        paymentSequence: s.paymentSequence,
        terminalResponseJson: s.terminalResponseJson,
        createdAt: now,
      );
}
