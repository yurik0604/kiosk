import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../../../objectbox.g.dart';
import '../../erp/domain/erp_failure.dart';
import '../../erp/domain/erp_sync_status.dart';
import '../domain/transaction_enums.dart';
import '../domain/txn_line_item.dart';
import '../domain/txn_outbox.dart';
import '../domain/txn_payment.dart';
import '../domain/txn_record.dart';
import '../domain/txn_snapshot.dart';
import 'receipt_number_service.dart';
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
///      tender(s) and move to `approved`.
///   3. [finalize] — after receipt delivery, run the balance-equation check,
///      set `completed`, and — in the SAME transaction — enqueue the outbox
///      rows for the BE server and ERP. This atomicity is the whole point of
///      the transactional-outbox pattern: the intent to sync can never be lost
///      relative to the persisted sale.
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
  /// [now] is injected so the session-duration math and receipt-number date are
  /// deterministic and testable.
  String begin({
    required TxnContextSnapshot context,
    required List<TxnLineSnapshot> lines,
    required TxnTotalsSnapshot totals,
    required DateTime sessionStartedAt,
    required DateTime now,
  }) {
    final uuid = _uuid.v4();
    final reserved = _receiptNumbers.reserve(
      kioskSlug: context.kioskSlug,
      now: now,
    );
    final receiptNumber = reserved.number;
    final erpPrefix = context.erpReferencePrefix;

    final record = TxnRecord(
      uuid: uuid,
      receiptNumber: receiptNumber,
      erpReference: erpPrefix == null
          ? null
          : ReceiptNumberService.erpReference(
              prefix: erpPrefix,
              now: now,
              seq: reserved.seq,
            ),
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
      'Txn $uuid ($receiptNumber): begin — pending, '
      '${lines.length} lines, total ${totals.grandTotal}',
    );
    return uuid;
  }

  /// Attaches the terminal result(s) and advances to `approved`. No-op with a
  /// warning if the record can't be found or isn't `pending`.
  ///
  /// When [erpPayload] is given (the kiosk posts to an ERP), the ERP outbox row
  /// is enqueued IN THE SAME write transaction: the money has been taken, so
  /// the intent to record the sale in the ERP must be durable from this exact
  /// moment — a crash before receipt delivery can't lose it. The payload is
  /// built from the persisted record and snapshotted into the row. If it can't
  /// be built (e.g. an item the ERP can't map), the row is still written, as
  /// `failed`, so the paid sale surfaces for staff instead of vanishing.
  void markApproved({
    required String uuid,
    required List<TxnPaymentSnapshot> payments,
    required DateTime now,
    Map<String, dynamic> Function(TxnRecord record)? erpPayload,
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

    if (erpPayload == null) {
      _repo.put(record);
      _log.i('Txn $uuid: approved — tendered ${record.amountTendered}');
      return;
    }

    _repo.box.store.runInTransaction(TxMode.write, () {
      record.erpStatus = ErpSyncStatus.pending;
      _repo.put(record);

      var payloadJson = '{}';
      var rowStatus = OutboxStatus.pending;
      String? error;
      try {
        payloadJson = jsonEncode(erpPayload(record));
      } catch (e) {
        error = e is ErpException ? e.message : e.toString();
        rowStatus = OutboxStatus.failed;
        record.erpStatus = ErpSyncStatus.failed;
        record.erpLastError = error;
        _repo.put(record);
      }
      _repo.putOutbox(
        TxnOutbox(
          txnUuid: record.uuid,
          destinationIndex: SyncDestination.erp.index,
          statusIndex: rowStatus.index,
          payloadJson: payloadJson,
          lastError: error,
          createdAt: now,
        ),
      );
    });
    _log.i(
      'Txn $uuid: approved — tendered ${record.amountTendered}; '
      'ERP ${record.erpStatus.name}'
      '${record.erpLastError == null ? '' : ' (${record.erpLastError})'}',
    );
  }

  /// Finalizes: validates the balance equation, marks `completed`, and enqueues
  /// outbox rows for BE + ERP in the same transaction. Returns the completed
  /// record, or null if it couldn't be found.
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

    // Atomic: persist the completed record AND its BE outbox row together, so
    // the sync intent is never lost relative to the sale. (The ERP row, when
    // the kiosk has an ERP, was already enqueued at approval — see
    // [markApproved].)
    _repo.box.store.runInTransaction(TxMode.write, () {
      _repo.put(record);
      _repo.putOutbox(
        TxnOutbox(
          txnUuid: record.uuid,
          destinationIndex: SyncDestination.beServer.index,
          statusIndex: OutboxStatus.pending.index,
          payloadJson: jsonEncode(buildSyncPayload(record)),
          createdAt: now,
        ),
      );
    });

    _log.i(
      'Txn $uuid (${record.receiptNumber}): completed — BE outbox '
      'enqueued',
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

  // --- Sync payload ---------------------------------------------------------

  /// Serializable snapshot pushed to the BE/ERP in Phase 2. Kept here (not on
  /// the entity) so the entity stays a pure ObjectBox model. Contains no
  /// prohibited card data — payment data is whatever the terminal returned,
  /// carried verbatim in [TxnPayment.terminalResponseJson].
  Map<String, dynamic> buildSyncPayload(TxnRecord r) {
    return {
      'schema_version': r.schemaVersion,
      'uuid': r.uuid,
      'receipt_number': r.receiptNumber,
      'invoice_number': r.invoiceNumber,
      // Store/kiosk context, flattened onto the root (no nested "kiosk" object).
      'kiosk_id': r.kioskId,
      'kiosk_name': r.kioskName,
      'location_id': r.storeLocationId,
      'location_label': r.storeLocationLabel,
      'group_id': r.groupId,
      'timing': {
        'session_started_at': r.sessionStartedAt.toUtc().toIso8601String(),
        'session_ended_at': r.sessionEndedAt?.toUtc().toIso8601String(),
        'approved_at': r.approvedAt?.toUtc().toIso8601String(),
        'completed_at': r.completedAt?.toUtc().toIso8601String(),
        'session_duration_ms': r.sessionDurationMs,
      },
      'customer': {
        'is_anonymous': r.isAnonymous,
        'member_id': r.memberId,
        'member_tier': r.memberTier,
        'member_discount_pct': r.memberDiscountPct,
        'phone': r.shopperPhone,
        'pii_consent': r.piiConsent,
        'phone_capture_source': r.phoneCaptureSource.name,
      },
      'money': {
        'currency': r.currencyCode,
        'subtotal': r.subtotal,
        'member_discount_amount': r.memberDiscountAmount,
        'tax_total': r.taxTotal,
        'grand_total': r.grandTotal,
        'amount_tendered': r.amountTendered,
      },
      'status': r.status.name,
      'status_reason': r.statusReason,
      'receipt': {
        'delivery': r.receiptDelivery.name,
        'exchange_slip_printed': r.exchangeSlipPrinted,
      },
      'erp': {
        'reference': r.erpReference,
        'status': r.erpStatus.name,
        'document_number': r.erpStatus == ErpSyncStatus.posted
            ? r.invoiceNumber
            : null,
      },
      'items': r.items
          .map(
            (i) => {
              'epc': i.epc,
              'barcode': i.barcode,
              'catalog_id': i.catalogId,
              'name': i.productName,
              'model': i.model,
              'variant': i.variantLabel,
              'quantity': i.quantity,
              'unit_price': i.unitPrice,
              'line_discount': i.lineDiscount,
              'line_tax': i.lineTax,
              'line_total': i.lineTotal,
            },
          )
          .toList(),
      'payments': r.payments
          .map(
            (p) => {
              'method': p.method.name,
              'amount': p.amount,
              'currency': p.currencyCode,
              'approved': p.approved,
              'result_reason': p.resultReason,
              'sequence': p.paymentSequence,
              // Verbatim terminal response — safe fields only, as returned.
              'terminal_response': _decodeJsonOrRaw(p.terminalResponseJson),
            },
          )
          .toList(),
    };
  }

  static dynamic _decodeJsonOrRaw(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return s;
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
