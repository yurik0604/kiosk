import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/erp/data/erp_item_code_resolver.dart';
import 'package:kiosk/src/features/erp/data/erp_sync_service.dart';
import 'package:kiosk/src/features/erp/data/otech/otech_api_client.dart';
import 'package:kiosk/src/features/erp/data/otech/otech_connector.dart';
import 'package:kiosk/src/features/erp/domain/erp_config.dart';
import 'package:kiosk/src/features/erp/domain/erp_connector.dart';
import 'package:kiosk/src/features/erp/domain/erp_failure.dart';
import 'package:kiosk/src/features/erp/domain/erp_sync_status.dart';
import 'package:kiosk/src/features/transaction/data/transaction_recorder.dart';
import 'package:kiosk/src/features/transaction/data/transaction_repository.dart';
import 'package:kiosk/src/features/transaction/domain/transaction_enums.dart';
import 'package:kiosk/src/features/transaction/domain/txn_record.dart';
import 'package:kiosk/src/features/transaction/domain/txn_snapshot.dart';

import '../transaction/transaction_test_store.dart';

/// Scripted connector: each postSale pops the next result (a doc number or an
/// ErpException).
class FakeConnector implements ErpConnector {
  final List<Object> postResults = [];
  final List<Map<String, dynamic>> posted = [];
  final List<({String doc, String phone})> sms = [];
  bool smsFails = false;

  @override
  bool get isEnabled => true;
  @override
  bool supportsTender(TxnPaymentMethod method) => true;
  @override
  List<ErpItemIssue> preflight(Iterable<ErpItemSource> items) => const [];
  @override
  String? get referencePrefix => 'K05';
  @override
  Map<String, dynamic> buildSalePayload(TxnRecord record) =>
      {'ref': record.erpReference, 'total': record.grandTotal};

  @override
  Future<String> postSale(Map<String, dynamic> payload) async {
    posted.add(payload);
    final next = postResults.removeAt(0);
    if (next is ErpException) throw next;
    return next as String;
  }

  @override
  bool get canSendInvoiceSms => true;

  @override
  Future<void> sendInvoiceSms({
    required String documentNumber,
    required String phone,
  }) async {
    if (smsFails) throw const ErpException(ErpFailureKind.transient, 'sms down');
    sms.add((doc: documentNumber, phone: phone));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late void Function() dispose;
  late TransactionRecorder recorder;
  late TransactionRepository repo;
  late FakeConnector connector;
  late DateTime now;
  late ErpSyncService sync;

  setUp(() async {
    final test = await openTestObjectBox('erp_sync');
    dispose = test.dispose;
    container = ProviderContainer(
      overrides: [objectBoxProvider.overrideWithValue(test.box)],
    );
    recorder = container.read(transactionRecorderProvider);
    repo = container.read(transactionRepositoryProvider);
    connector = FakeConnector();
    now = DateTime(2026, 8, 2, 12);
    sync = ErpSyncService(
      repository: repo,
      connector: () => connector,
      clock: () => now,
      random: Random(1),
    );
  });

  tearDown(() {
    container.dispose();
    dispose();
  });

  String paidSale({String? phone}) {
    final uuid = recorder.begin(
      context: TxnContextSnapshot(
        kioskSlug: 'kiosk5',
        shopperPhone: phone,
        erpReferencePrefix: 'K05',
      ),
      lines: const [TxnLineSnapshot(unitPrice: 50, lineTotal: 50)],
      totals: const TxnTotalsSnapshot(subtotal: 50, grandTotal: 50),
      sessionStartedAt: now,
      now: now,
    );
    recorder.markApproved(
      uuid: uuid,
      now: now,
      payments: const [TxnPaymentSnapshot(amount: 50, approved: true)],
      erpPayload: connector.buildSalePayload,
    );
    return uuid;
  }

  test('syncTransaction posts the row and stores the document number',
      () async {
    final uuid = paidSale();
    connector.postResults.add('201000410');

    final outcome = await sync.syncTransaction(uuid);

    expect(outcome.isPosted, isTrue);
    expect(outcome.documentNumber, '201000410');
    expect(connector.posted.single, {'ref': 'K05260802000001', 'total': 50.0});
    final rec = repo.findByUuid(uuid)!;
    expect(rec.invoiceNumber, '201000410');
    expect(rec.erpStatus, ErpSyncStatus.posted);
    expect(rec.erpPostedAt, now);
    final row = repo.outboxFor(uuid, SyncDestination.erp)!;
    expect(row.status, OutboxStatus.synced);
    expect(row.attemptCount, 1);
    // A second sync is a no-op that reports the stored document.
    expect((await sync.syncTransaction(uuid)).documentNumber, '201000410');
    expect(connector.posted, hasLength(1));
  });

  test('transient failure re-queues with backoff; the drain retries when due',
      () async {
    final uuid = paidSale();
    connector.postResults
      ..add(const ErpException(ErpFailureKind.transient, 'timeout'))
      ..add('201000411');

    final first = await sync.syncTransaction(uuid);
    expect(first.isPosted, isFalse);
    var row = repo.outboxFor(uuid, SyncDestination.erp)!;
    expect(row.status, OutboxStatus.pending);
    expect(row.lastError, 'timeout');
    expect(row.nextAttemptAt!.isAfter(now), isTrue);
    expect(repo.findByUuid(uuid)!.erpStatus, ErpSyncStatus.pending);

    // Not due yet → nothing sent.
    expect(await sync.drainDue(), 0);
    expect(connector.posted, hasLength(1));

    now = now.add(const Duration(minutes: 5));
    expect(await sync.drainDue(), 1);
    row = repo.outboxFor(uuid, SyncDestination.erp)!;
    expect(row.status, OutboxStatus.synced);
    expect(row.attemptCount, 2);
    expect(repo.findByUuid(uuid)!.invoiceNumber, '201000411');
  });

  test('a data rejection parks the sale as failed; staff requeue retries',
      () async {
    final uuid = paidSale();
    connector.postResults
        .add(const ErpException(ErpFailureKind.data, 'mach kod:99 does not exists'));

    await sync.syncTransaction(uuid);
    expect(repo.outboxFor(uuid, SyncDestination.erp)!.status,
        OutboxStatus.failed);
    var rec = repo.findByUuid(uuid)!;
    expect(rec.erpStatus, ErpSyncStatus.failed);
    expect(rec.erpLastError, contains('does not exists'));

    // Parked rows are never drained automatically.
    now = now.add(const Duration(hours: 1));
    expect(await sync.drainDue(), 0);

    expect(sync.requeue(uuid), isTrue);
    connector.postResults.add('201000412');
    final outcome = await sync.syncTransaction(uuid);
    expect(outcome.documentNumber, '201000412');
    rec = repo.findByUuid(uuid)!;
    expect(rec.erpStatus, ErpSyncStatus.posted);
    expect(rec.erpLastError, isNull);
  });

  test('config failures back off long and stop the drain pass', () async {
    final a = paidSale();
    paidSale();
    connector.postResults.add(
        const ErpException(ErpFailureKind.config, 'Login to POS Failed'));

    await sync.drainDue();
    expect(connector.posted, hasLength(1), reason: 'pass stopped early');
    final row = repo.outboxFor(a, SyncDestination.erp)!;
    expect(row.status, OutboxStatus.pending);
    expect(row.nextAttemptAt, now.add(ErpSyncService.configBackoff));
  });

  test('rows left in flight by a crash are re-queued at startup', () async {
    final uuid = paidSale();
    final row = repo.outboxFor(uuid, SyncDestination.erp)!
      ..status = OutboxStatus.inflight;
    repo.putOutbox(row);

    expect(sync.recoverInflight(), 1);
    expect(repo.outboxFor(uuid, SyncDestination.erp)!.status,
        OutboxStatus.pending);
  });

  test('a deferred invoice SMS is sent once the sale is posted', () async {
    final uuid = paidSale();
    // Checkout couldn't reach the ERP; shopper chose SMS.
    connector.postResults
        .add(const ErpException(ErpFailureKind.transient, 'offline'));
    await sync.syncTransaction(uuid);
    expect(await sync.sendInvoiceSms(uuid, phone: '0521234567'), isFalse,
        reason: 'not posted yet → deferred');
    recorder.finalize(
      uuid: uuid,
      now: now,
      receipt: const TxnReceiptSnapshot(
        delivery: TxnReceiptDelivery.sms,
        smsPhone: '0521234567',
      ),
    );

    now = now.add(const Duration(minutes: 5));
    connector.postResults.add('201000413');
    await sync.drainDue();

    expect(connector.sms.single, (doc: '201000413', phone: '0521234567'));
    expect(repo.findByUuid(uuid)!.erpInvoiceSmsSentAt, isNotNull);
    // Not sent twice.
    await sync.drainDue();
    expect(connector.sms, hasLength(1));
  });

  test('invoice SMS retries are bounded', () async {
    final uuid = paidSale();
    connector.postResults.add('201000414');
    await sync.syncTransaction(uuid);
    recorder.finalize(
      uuid: uuid,
      now: now,
      receipt: const TxnReceiptSnapshot(
        delivery: TxnReceiptDelivery.sms,
        smsPhone: '0521234567',
      ),
    );
    connector.smsFails = true;
    for (var i = 0; i < ErpSyncService.maxInvoiceSmsAttempts + 2; i++) {
      await sync.drainDue();
    }
    expect(repo.findByUuid(uuid)!.erpInvoiceSmsAttempts,
        ErpSyncService.maxInvoiceSmsAttempts);
  });

  group('OtechConnector duplicate reference', () {
    const config = ErpConfig(
      vendor: ErpVendor.otech,
      enabled: true,
      username: 'u',
      password: 'p',
      cashAccount: 13,
      warehouse: '01',
      vatPct: 18,
    );

    OtechConnector otech(Map<String, http.Response> byFunction) =>
        OtechConnector(
          config: config,
          kioskId: 5,
          client: OtechApiClient(
            baseUri: Uri.parse('https://api.otech.co.il:21443/webservice'),
            username: 'u',
            password: 'p',
            timeout: const Duration(seconds: 5),
            client: MockClient(
                (req) async => byFunction[req.url.pathSegments.last]!),
          ),
        );

    final payload = {
      'SaveSaleDetailsCommand': {
        'Tehuda': {
          'doc_asm': 'K05260802000001',
          'doc_date': '2026-08-02T12:00:00+03:00',
        },
      },
    };

    test('a duplicate is resolved to the existing document', () async {
      final c = otech({
        'Savesale': http.Response(
            jsonEncode({
              'HasError': true,
              'ErrorMessage': 'doc_asm K05260802000001 already exists',
            }),
            200),
        'GetInvoiceList': http.Response(
            jsonEncode({
              'HasError': false,
              'DocList': [
                {'doc_num': 201000410, 'doc_asm': 'K05260802000001'},
              ],
            }),
            200),
      });
      expect(await c.postSale(payload), '201000410');
    });

    test('a duplicate that cannot be found is parked as a data error', () {
      final c = otech({
        'Savesale': http.Response(
            jsonEncode({
              'HasError': true,
              'ErrorMessage': 'doc_asm already exists',
            }),
            200),
        'GetInvoiceList':
            http.Response(jsonEncode({'HasError': false, 'DocList': []}), 200),
      });
      expect(
        c.postSale(payload),
        throwsA(isA<ErpException>()
            .having((e) => e.kind, 'kind', ErpFailureKind.data)),
      );
    });

    test('OTECH accepts card tenders only', () {
      final c = otech(const {});
      expect(c.supportsTender(TxnPaymentMethod.creditCard), isTrue);
      expect(c.supportsTender(TxnPaymentMethod.giftCard), isFalse);
      expect(c.referencePrefix, '005');
    });
  });
}
