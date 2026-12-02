import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/erp/domain/erp_sync_status.dart';
import 'package:kiosk/src/features/transaction/data/sale_api.dart';
import 'package:kiosk/src/features/transaction/data/sale_payload.dart';
import 'package:kiosk/src/features/transaction/data/sale_sync_service.dart';
import 'package:kiosk/src/features/transaction/data/transaction_recorder.dart';
import 'package:kiosk/src/features/transaction/data/transaction_repository.dart';
import 'package:kiosk/src/features/transaction/domain/transaction_enums.dart';
import 'package:kiosk/src/features/transaction/domain/txn_outbox.dart';
import 'package:kiosk/src/features/transaction/domain/txn_snapshot.dart';

import 'transaction_test_store.dart';

/// Scripted backend: each report pops the next result.
class FakeSaleApi implements SaleApi {
  final List<SaleApiResult> reports = [];
  final List<SaleApiResult> statuses = [];
  final List<Map<String, dynamic>> sent = [];
  final List<String> statusAsked = [];

  @override
  Future<SaleApiResult> report(Map<String, dynamic> payload) async {
    sent.add(payload);
    return reports.removeAt(0);
  }

  @override
  Future<SaleApiResult> status(String uuid) async {
    statusAsked.add(uuid);
    return statuses.removeAt(0);
  }
}

SaleApiResult ok(ErpSyncStatus erp, {String? invoice}) => SaleApiResult(
  SaleApiOutcome.ok,
  state: SaleRemoteState(erpStatus: erp, invoiceNumber: invoice),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late void Function() dispose;
  late TransactionRecorder recorder;
  late TransactionRepository repo;
  late FakeSaleApi api;
  late DateTime now;
  late SaleSyncService sync;

  setUp(() async {
    final test = await openTestObjectBox('sale_sync');
    dispose = test.dispose;
    container = ProviderContainer(
      overrides: [objectBoxProvider.overrideWithValue(test.box)],
    );
    recorder = container.read(transactionRecorderProvider);
    repo = container.read(transactionRepositoryProvider);
    api = FakeSaleApi();
    now = DateTime(2026, 8, 2, 12);
    sync = SaleSyncService(
      repository: repo,
      api: () => api,
      clock: () => now,
      random: Random(1),
    );
  });

  tearDown(() {
    container.dispose();
    dispose();
  });

  String paidSale({bool erp = true}) {
    final uuid = recorder.begin(
      context: const TxnContextSnapshot(kioskSlug: 'kiosk5'),
      lines: const [TxnLineSnapshot(unitPrice: 50, lineTotal: 50)],
      totals: const TxnTotalsSnapshot(subtotal: 50, grandTotal: 50),
      sessionStartedAt: now,
      now: now,
    );
    recorder.markApproved(
      uuid: uuid,
      now: now,
      payments: const [TxnPaymentSnapshot(amount: 50, approved: true)],
      erpExpected: erp,
    );
    return uuid;
  }

  TxnOutbox row(String uuid) => repo.outboxFor(uuid, SyncDestination.beServer)!;

  const fast = Duration(milliseconds: 5);

  test('checkout waits for the invoice number and stores it', () async {
    final uuid = paidSale();
    api.reports.add(ok(ErpSyncStatus.pending));
    api.statuses
      ..add(ok(ErpSyncStatus.pending))
      ..add(const SaleApiResult(SaleApiOutcome.transient, message: 'blip'))
      ..add(ok(ErpSyncStatus.posted, invoice: '201000410'));

    final outcome = await sync.syncAndAwaitInvoice(uuid, interval: fast);

    expect(outcome.invoiceNumber, '201000410');
    expect(api.sent.single['uuid'], uuid);
    expect(api.statusAsked, [uuid, uuid, uuid]);
    final rec = repo.findByUuid(uuid)!;
    expect(rec.invoiceNumber, '201000410');
    expect(rec.erpStatus, ErpSyncStatus.posted);
    expect(row(uuid).status, OutboxStatus.synced);
  });

  test('checkout stops waiting when the budget is over', () async {
    final uuid = paidSale();
    api.reports.add(ok(ErpSyncStatus.pending));
    api.statuses.addAll(
      List.filled(1000, ok(ErpSyncStatus.pending)),
    );

    final outcome = await sync.syncAndAwaitInvoice(
      uuid,
      interval: fast,
      budget: const Duration(milliseconds: 40),
    );
    expect(outcome.invoiceNumber, isNull);
    expect(outcome.skipped, isNotNull);

    // It really stopped asking; the sale is safe with the backend.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final asked = api.statusAsked.length;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(api.statusAsked, hasLength(asked));
    expect(row(uuid).status, OutboxStatus.synced);
  });

  test('checkout does not wait without a network, or after a rejection', () async {
    for (final (result, expected) in [
      (
        const SaleApiResult(SaleApiOutcome.transient, message: 'offline'),
        OutboxStatus.pending,
      ),
      (ok(ErpSyncStatus.failed), OutboxStatus.synced),
      (ok(ErpSyncStatus.notRequired), OutboxStatus.synced),
    ]) {
      final uuid = paidSale();
      api.reports.add(result);
      final outcome = await sync.syncAndAwaitInvoice(uuid, interval: fast);
      expect(outcome.invoiceNumber, isNull);
      expect(row(uuid).status, expected);
    }
    expect(api.statusAsked, isEmpty);
  });

  test('checkout asks for the outcome of a report the worker sent', () async {
    final uuid = paidSale();
    api.reports.add(ok(ErpSyncStatus.pending));
    api.statuses
      ..add(ok(ErpSyncStatus.pending)) // the drain's own refresh
      ..add(ok(ErpSyncStatus.posted, invoice: '7'));
    await sync.drainDue();

    final outcome = await sync.syncAndAwaitInvoice(uuid, interval: fast);

    expect(outcome.invoiceNumber, '7');
    expect(api.sent, hasLength(1), reason: 'not reported twice');
  });

  test('transient failure backs off; the drain resends when due', () async {
    final uuid = paidSale();
    api.reports
      ..add(const SaleApiResult(SaleApiOutcome.transient, message: 'timeout'))
      ..add(ok(ErpSyncStatus.notRequired));

    await sync.syncNow(uuid);
    expect(row(uuid).status, OutboxStatus.pending);
    expect(row(uuid).nextAttemptAt!.isAfter(now), isTrue);
    expect(await sync.drainDue(), 0, reason: 'not due yet');

    now = now.add(const Duration(minutes: 5));
    expect(await sync.drainDue(), 1);
    expect(row(uuid).status, OutboxStatus.synced);
    expect(row(uuid).attemptCount, 2);
  });

  test('a refused report is parked, never resent blindly', () async {
    final uuid = paidSale();
    api.reports.add(
      const SaleApiResult(SaleApiOutcome.rejected, message: 'HTTP 400: totals'),
    );

    await sync.syncNow(uuid);
    expect(row(uuid).status, OutboxStatus.failed);
    expect(row(uuid).lastError, contains('totals'));

    now = now.add(const Duration(hours: 1));
    expect(await sync.drainDue(), 0);
    expect(api.sent, hasLength(1));

    // Staff resend rebuilds the report and sends it.
    expect(sync.requeue(uuid), isTrue);
    api.reports.add(ok(ErpSyncStatus.notRequired));
    expect((await sync.syncNow(uuid)).isSent, isTrue);
  });

  test('config failures wait long and stop the pass', () async {
    final a = paidSale();
    paidSale();
    api.reports.add(const SaleApiResult(SaleApiOutcome.config, message: 'HTTP 401'));

    await sync.drainDue();
    expect(api.sent, hasLength(1));
    expect(row(a).nextAttemptAt, now.add(SaleSyncService.configBackoff));
  });

  test('a report replaced while in flight is sent again', () async {
    final uuid = paidSale();
    // The backend answers only after the sale completes (finalize re-arms).
    api.reports.add(ok(ErpSyncStatus.notRequired));
    final pending = sync.syncNow(uuid);
    recorder.finalize(
      uuid: uuid,
      now: now,
      receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
    );
    await pending;

    expect(row(uuid).status, OutboxStatus.pending);
    api.reports.add(ok(ErpSyncStatus.notRequired));
    await sync.drainDue();
    expect(api.sent.last['status'], 'completed');
    expect(row(uuid).status, OutboxStatus.synced);
  });

  test('the drain refreshes delivered sales awaiting the ERP', () async {
    final uuid = paidSale();
    api.reports.add(ok(ErpSyncStatus.pending));
    await sync.syncNow(uuid);

    api.statuses.add(ok(ErpSyncStatus.posted, invoice: '201000411'));
    await sync.drainDue();

    expect(api.statusAsked, [uuid]);
    expect(repo.findByUuid(uuid)!.invoiceNumber, '201000411');
  });

  test('reports left in flight by a crash are re-queued', () async {
    final uuid = paidSale();
    repo.putOutbox(row(uuid)..status = OutboxStatus.inflight);
    expect(sync.recoverInflight(), 1);
    expect(row(uuid).status, OutboxStatus.pending);
  });

  test('a sale unknown to the backend does not hold up the others', () async {
    final older = paidSale();
    now = now.add(const Duration(minutes: 1));
    final newer = paidSale();
    for (final uuid in [older, newer]) {
      repo.putOutbox(row(uuid)..status = OutboxStatus.synced);
    }
    // Newest first: the unknown one is asked about first.
    api.statuses
      ..add(const SaleApiResult(SaleApiOutcome.config, message: 'HTTP 404'))
      ..add(ok(ErpSyncStatus.posted, invoice: '9'));
    await sync.drainDue();
    expect(api.statusAsked, [newer, older]);
    expect(repo.findByUuid(older)!.invoiceNumber, '9');
  });

  test('a sale of another kiosk waits until that kiosk is back', () async {
    final uuid = paidSale();
    var mine = false;
    final reassigned = SaleSyncService(
      repository: repo,
      api: () => api,
      belongsHere: (_) => mine,
      clock: () => now,
      random: Random(1),
    );
    expect(await reassigned.drainDue(), 0);
    expect((await reassigned.syncNow(uuid)).skipped, isNotNull);
    expect(api.sent, isEmpty);
    expect(row(uuid).status, OutboxStatus.pending);
    expect(row(uuid).attemptCount, 0);

    mine = true;
    api.reports.add(ok(ErpSyncStatus.notRequired));
    expect(await reassigned.drainDue(), 1);
  });

  test('a sale survives an app restart without a network', () async {
    final uuid = paidSale();
    api.reports.add(
      const SaleApiResult(SaleApiOutcome.transient, message: 'offline'),
    );
    await sync.syncNow(uuid);

    final restarted = SaleSyncService(
      repository: repo,
      api: () => api,
      clock: () => now,
      random: Random(1),
    );
    restarted.recoverInflight();
    expect(restarted.parkLegacyRows(), 0, reason: 'a current report');
    now = now.add(const Duration(hours: 5));
    api.reports.add(ok(ErpSyncStatus.notRequired));
    expect(await restarted.drainDue(), 1);
    expect(row(uuid).status, OutboxStatus.synced);
  });

  group('sales of an earlier app version', () {
    String legacySale() {
      final uuid = recorder.begin(
        context: const TxnContextSnapshot(kioskSlug: 'kiosk5'),
        lines: const [TxnLineSnapshot(unitPrice: 50, lineTotal: 50)],
        totals: const TxnTotalsSnapshot(subtotal: 50, grandTotal: 50),
        sessionStartedAt: now,
        now: now,
      );
      repo.put(
        repo.findByUuid(uuid)!
          ..terminalReference = null
          ..approvedAt = now
          ..status = TxnStatus.completed,
      );
      return uuid;
    }

    void queue(String uuid, SyncDestination to, OutboxStatus status) =>
        repo.putOutbox(
          TxnOutbox(
            txnUuid: uuid,
            destinationIndex: to.index,
            statusIndex: status.index,
            payloadJson: jsonEncode({'uuid': uuid, 'items': <Object>[]}),
            createdAt: now,
          ),
        );

    test('are parked, never sent on their own', () async {
      final uuid = legacySale();
      queue(uuid, SyncDestination.beServer, OutboxStatus.inflight);
      queue(uuid, SyncDestination.erp, OutboxStatus.pending);
      sync.recoverInflight();

      expect(sync.parkLegacyRows(), 2);
      expect(row(uuid).status, OutboxStatus.failed);
      expect(row(uuid).lastError, SalePayload.legacyNote);
      expect(
        repo.outboxFor(uuid, SyncDestination.erp)!.status,
        OutboxStatus.failed,
      );
      expect(await sync.drainDue(), 0);
      expect(api.sent, isEmpty);
      expect(sync.parkLegacyRows(), 0, reason: 'idempotent');
    });

    test('staff can send one, in the current format', () async {
      final uuid = legacySale();
      queue(uuid, SyncDestination.beServer, OutboxStatus.pending);
      sync.parkLegacyRows();

      expect(sync.requeue(uuid), isTrue);
      expect(sync.parkLegacyRows(), 0, reason: 'a restart keeps it queued');
      api.reports.add(ok(ErpSyncStatus.notRequired));
      expect((await sync.syncNow(uuid)).isSent, isTrue);
      expect(api.sent.single['lines'], hasLength(1));
    });

    test('one the kiosk posted to the ERP itself is not sent again', () {
      final uuid = legacySale();
      queue(uuid, SyncDestination.erp, OutboxStatus.synced);
      expect(sync.requeue(uuid), isFalse);
    });

    test('finishing one after an update does not send it', () {
      final uuid = legacySale();
      recorder.finalize(
        uuid: uuid,
        now: now,
        receipt: const TxnReceiptSnapshot(),
      );
      expect(row(uuid).status, OutboxStatus.failed);
      expect(row(uuid).lastError, SalePayload.legacyNote);
    });
  });

  test('HTTP replies are classified', () {
    final posted = HttpSaleApi.classify(
      201,
      '{"erp":{"status":"posted","invoice_number":"9","error":"",'
      '"run_id":4,"finished_at":"2026-12-02T10:00:00Z"},'
      '"invoice_sms":{"status":"not_requested"}}',
    ).state!;
    expect(posted.invoiceNumber, '9');
    expect(posted.erpLastError, isNull);
    expect(posted.erpPostedAt, DateTime.utc(2026, 12, 2, 10));

    final failed = HttpSaleApi.classify(
      200,
      '{"erp":{"status":"failed","invoice_number":null,"error":"no item",'
      '"finished_at":"2026-12-02T10:00:00Z"}}',
    ).state!;
    expect(failed.erpStatus, ErpSyncStatus.failed);
    expect(failed.erpLastError, 'no item');
    expect(failed.erpPostedAt, isNull);

    expect(HttpSaleApi.classify(200, 'nope').outcome, SaleApiOutcome.transient);
    expect(HttpSaleApi.classify(400, '{}').outcome, SaleApiOutcome.rejected);
    expect(HttpSaleApi.classify(409, '{}').outcome, SaleApiOutcome.rejected);
    expect(HttpSaleApi.classify(401, '').outcome, SaleApiOutcome.config);
    expect(HttpSaleApi.classify(404, '').outcome, SaleApiOutcome.config);
    expect(HttpSaleApi.classify(503, '').outcome, SaleApiOutcome.transient);
    expect(HttpSaleApi.classify(429, '').outcome, SaleApiOutcome.transient);
  });
}
