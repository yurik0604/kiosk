import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/erp/domain/erp_failure.dart';
import 'package:kiosk/src/features/erp/domain/erp_sync_status.dart';
import 'package:kiosk/src/features/transaction/data/receipt_number_service.dart';
import 'package:kiosk/src/features/transaction/data/transaction_recorder.dart';
import 'package:kiosk/src/features/transaction/data/transaction_repository.dart';
import 'package:kiosk/src/features/transaction/domain/transaction_enums.dart';
import 'package:kiosk/src/features/transaction/domain/txn_snapshot.dart';

import 'transaction_test_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late void Function() dispose;
  late TransactionRecorder recorder;
  late TransactionRepository repo;

  setUp(() async {
    final test = await openTestObjectBox('recorder');
    dispose = test.dispose;
    container = ProviderContainer(
      overrides: [objectBoxProvider.overrideWithValue(test.box)],
    );
    recorder = container.read(transactionRecorderProvider);
    repo = container.read(transactionRepositoryProvider);
  });

  tearDown(() {
    container.dispose();
    dispose();
  });

  TxnContextSnapshot context({String? phone, String? memberId}) =>
      TxnContextSnapshot(
        kioskId: 3,
        kioskSlug: 'kiosk5',
        kioskName: 'kiosk5',
        storeLocationId: 5,
        storeLocationLabel: 'DT-01',
        groupId: 7,
        tenantId: 1,
        tenantSlug: 'elsrad',
        operatorUserId: '42',
        currencyCode: 'ILS',
        memberId: memberId,
        memberFullName: memberId == null ? null : 'Yuri',
        memberTier: memberId == null ? null : 'gold',
        memberDiscountPct: memberId == null ? 0 : 5,
        shopperPhone: phone,
        piiConsent: phone != null,
        phoneCaptureSource: phone == null
            ? PhoneCaptureSource.none
            : PhoneCaptureSource.enteredForReceipt,
      );

  List<TxnLineSnapshot> twoLines() => const [
        TxnLineSnapshot(
          epc: 'EPC-A',
          barcode: '111',
          productName: 'Shirt',
          variantLabel: 'M · Black',
          unitPrice: 60,
          lineTotal: 60,
        ),
        TxnLineSnapshot(
          epc: 'EPC-B',
          barcode: '222',
          productName: 'Pants',
          variantLabel: 'L · Blue',
          unitPrice: 40,
          lineTotal: 40,
        ),
      ];

  final t0 = DateTime(2026, 8, 2, 10, 0, 0);

  String beginTxn({String? phone, TxnTotalsSnapshot? totals}) => recorder.begin(
        context: context(phone: phone),
        lines: twoLines(),
        totals: totals ??
            const TxnTotalsSnapshot(
              subtotal: 100,
              grandTotal: 100,
            ),
        sessionStartedAt: t0,
        now: t0.add(const Duration(minutes: 3)),
      );

  test('begin persists a pending record with lines and a receipt number', () {
    final uuid = beginTxn();

    final rec = repo.findByUuid(uuid)!;
    expect(rec.status, TxnStatus.pending);
    expect(rec.items, hasLength(2));
    expect(rec.items.map((i) => i.epc), containsAll(['EPC-A', 'EPC-B']));
    expect(rec.receiptNumber, startsWith('kiosk5-20260802-'));
    expect(rec.grandTotal, 100);
    expect(rec.isAnonymous, isTrue);
  });

  test('full lifecycle: begin -> approved -> finalize completes + enqueues '
      'the BE outbox row (no ERP row without an ERP)', () {
    final uuid = beginTxn(phone: '0543383969');

    recorder.markApproved(
      uuid: uuid,
      now: t0.add(const Duration(minutes: 3, seconds: 2)),
      payments: const [
        TxnPaymentSnapshot(
          method: TxnPaymentMethod.creditCard,
          amount: 100,
          currencyCode: 'ILS',
          approved: true,
          terminalResponseJson: '{"auth":"OK123","last4":"4242"}',
        ),
      ],
    );

    var rec = repo.findByUuid(uuid)!;
    expect(rec.status, TxnStatus.approved);
    expect(rec.amountTendered, 100);
    expect(rec.approvedAt, isNotNull);

    final completed = recorder.finalize(
      uuid: uuid,
      now: t0.add(const Duration(minutes: 3, seconds: 5)),
      receipt: const TxnReceiptSnapshot(
        delivery: TxnReceiptDelivery.print,
        exchangeSlipPrinted: true,
      ),
    );

    expect(completed, isNotNull);
    rec = repo.findByUuid(uuid)!;
    expect(rec.status, TxnStatus.completed);
    expect(rec.receiptDelivery, TxnReceiptDelivery.print);
    expect(rec.exchangeSlipPrinted, isTrue);
    expect(rec.sessionDurationMs, greaterThan(0));
    // Only the BE row: this kiosk has no ERP, so nothing would drain an ERP row.
    expect(repo.pendingOutboxCount(), 1);
    expect(repo.outboxFor(uuid, SyncDestination.beServer), isNotNull);
    expect(repo.outboxFor(uuid, SyncDestination.erp), isNull);
    expect(rec.erpStatus, ErpSyncStatus.notRequired);
    // Balance reconciled: no discrepancy recorded.
    expect(rec.statusReason, isNull);
  });

  test('balance mismatch is flagged in statusReason but still completes', () {
    // Grand total 100 but tender only 90 → Δ10 mismatch.
    final uuid = beginTxn(
      totals: const TxnTotalsSnapshot(subtotal: 100, grandTotal: 100),
    );
    recorder.markApproved(
      uuid: uuid,
      now: t0,
      payments: const [
        TxnPaymentSnapshot(amount: 90, approved: true),
      ],
    );
    recorder.finalize(
      uuid: uuid,
      now: t0,
      receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
    );

    final rec = repo.findByUuid(uuid)!;
    expect(rec.status, TxnStatus.completed);
    expect(rec.statusReason, contains('balance mismatch'));
  });

  test('sync payload contains no prohibited card fields', () {
    final uuid = beginTxn();
    recorder.markApproved(
      uuid: uuid,
      now: t0,
      payments: const [
        TxnPaymentSnapshot(
          method: TxnPaymentMethod.creditCard,
          amount: 100,
          approved: true,
          terminalResponseJson: '{"auth":"OK","last4":"4242"}',
        ),
      ],
    );
    final rec = repo.findByUuid(uuid)!;
    final json = jsonEncode(recorder.buildSyncPayload(rec)).toLowerCase();

    // PCI: prohibited elements must never appear anywhere in the payload.
    for (final banned in ['cvv', 'cvc', 'track', 'pin_block', 'fullpan']) {
      expect(json.contains(banned), isFalse, reason: 'must not contain $banned');
    }
    // The verbatim terminal response is carried through.
    expect(json.contains('last4'), isTrue);
  });

  test('markFailed records a failed attempt without an outbox row', () {
    final uuid = beginTxn();
    recorder.markFailed(uuid: uuid, reason: 'Card declined', now: t0);

    final rec = repo.findByUuid(uuid)!;
    expect(rec.status, TxnStatus.failed);
    expect(rec.statusReason, 'Card declined');
    expect(repo.pendingOutboxCount(), 0);
  });

  group('lookups', () {
    test('findByReceiptNumber / findByPhone / findByEpc resolve the record',
        () {
      final uuid = beginTxn(phone: '0543383969');
      final rec = repo.findByUuid(uuid)!;

      expect(repo.findByReceiptNumber(rec.receiptNumber)?.uuid, uuid);
      expect(repo.findByPhone('0543383969').map((r) => r.uuid), contains(uuid));
      expect(repo.findByEpc('EPC-A').map((r) => r.uuid), contains(uuid));
      expect(repo.findByEpc('NOPE'), isEmpty);
    });
  });

  group('paginated browser query — page()', () {
    test('lists all newest-first with no filter and reports totalCount', () {
      final u1 = beginTxn(phone: '0500000001');
      final u2 = beginTxn(phone: '0500000002');

      final page = repo.page();
      expect(page.totalCount, 2);
      expect(page.items, hasLength(2));
      // id-descending == newest first: the second insert leads.
      expect(page.items.first.uuid, u2);
      expect(page.items.last.uuid, u1);
      expect(page.hasMore, isFalse);
    });

    test('cursor paging returns the next page and stops at the end', () {
      for (var i = 0; i < 3; i++) {
        beginTxn(phone: '05000000$i');
      }
      final first = repo.page(pageSize: 2);
      expect(first.items, hasLength(2));
      expect(first.hasMore, isTrue);
      expect(first.nextCursor, isNotNull);

      final second = repo.page(pageSize: 2, cursor: first.nextCursor);
      expect(second.items, hasLength(1));
      expect(second.hasMore, isFalse);
      // No overlap between pages.
      final firstIds = first.items.map((r) => r.id).toSet();
      expect(firstIds.contains(second.items.single.id), isFalse);
    });

    test('default search matches receipt number OR phone (case-insensitive)',
        () {
      final uuid = beginTxn(phone: '0543383969');
      final rec = repo.findByUuid(uuid)!;

      // by phone substring
      final byPhone = repo.page(search: '43383');
      expect(byPhone.items.map((r) => r.uuid), contains(uuid));
      expect(byPhone.totalCount, 1);

      // by receipt number substring, mixed case
      final byReceipt = repo.page(search: rec.receiptNumber.toUpperCase());
      expect(byReceipt.items.map((r) => r.uuid), contains(uuid));

      // no match
      expect(repo.page(search: 'zzz-nope').items, isEmpty);
      expect(repo.page(search: 'zzz-nope').totalCount, 0);
    });

    test('EPC search matches line-item EPC and excludes non-matches', () {
      final uuid = beginTxn(phone: '0500000009');

      final hit = repo.page(search: 'EPC-A', byEpc: true);
      expect(hit.items.map((r) => r.uuid), contains(uuid));
      expect(hit.totalCount, 1);

      // A default (receipt/phone) search for an EPC value must NOT match.
      expect(repo.page(search: 'EPC-A').items, isEmpty);

      // EPC search for a missing tag is empty.
      expect(repo.page(search: 'EPC-ZZZ', byEpc: true).items, isEmpty);
    });
  });

  group('unsynced badge count — pendingTransactionCount()', () {
    test('counts distinct transactions, not per-destination outbox rows', () {
      final uuid = beginTxn(phone: '0543383969');
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
        erpPayload: (_) => {'sale': true},
      );
      recorder.finalize(
        uuid: uuid,
        now: t0,
        receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
      );

      // One sale on an ERP kiosk → one row PER destination in the raw count …
      expect(repo.pendingOutboxCount(), SyncDestination.values.length);
      // … but the badge counts the single distinct transaction.
      expect(repo.pendingTransactionCount(), 1);
    });

    test('two finalized sales count as two unsynced transactions', () {
      for (final phone in ['0500000001', '0500000002']) {
        final uuid = beginTxn(phone: phone);
        recorder.markApproved(
          uuid: uuid,
          now: t0,
          payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
          erpPayload: (_) => {'sale': true},
        );
        recorder.finalize(
          uuid: uuid,
          now: t0,
          receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
        );
      }
      expect(repo.pendingOutboxCount(), 2 * SyncDestination.values.length);
      expect(repo.pendingTransactionCount(), 2);
    });
  });

  group('receipt numbers', () {
    test('are sequential and unique per kiosk-day', () {
      final service = container.read(receiptNumberServiceProvider);
      final n1 = service.next(kioskSlug: 'kiosk5', now: t0);
      final n2 = service.next(kioskSlug: 'kiosk5', now: t0);
      final n3 = service.next(kioskSlug: 'kiosk5', now: t0);
      expect(n1, 'kiosk5-20260802-000001');
      expect(n2, 'kiosk5-20260802-000002');
      expect(n3, 'kiosk5-20260802-000003');
      expect({n1, n2, n3}, hasLength(3));
    });

    test('reset per day and are independent per kiosk', () {
      final service = container.read(receiptNumberServiceProvider);
      final day1 = service.next(kioskSlug: 'kiosk5', now: t0);
      final day2 =
          service.next(kioskSlug: 'kiosk5', now: t0.add(const Duration(days: 1)));
      final other = service.next(kioskSlug: 'kiosk9', now: t0);
      expect(day1, 'kiosk5-20260802-000001');
      expect(day2, 'kiosk5-20260803-000001');
      expect(other, 'kiosk9-20260802-000001');
    });
  });

  group('ERP outbox', () {
    String beginErpTxn() => recorder.begin(
          context: TxnContextSnapshot(
            kioskId: 3,
            kioskSlug: 'kiosk5',
            currencyCode: 'ILS',
            erpReferencePrefix: 'K05',
          ),
          lines: twoLines(),
          totals: const TxnTotalsSnapshot(subtotal: 100, grandTotal: 100),
          sessionStartedAt: t0,
          now: t0,
        );

    test('begin issues a compact ERP reference from the receipt counter', () {
      final first = repo.findByUuid(beginErpTxn())!;
      final second = repo.findByUuid(beginErpTxn())!;
      expect(first.erpReference, 'K05260802000001');
      expect(second.erpReference, 'K05260802000002');
      expect(first.erpReference!.length, lessThanOrEqualTo(15));
      // No prefix → no ERP reference.
      expect(repo.findByUuid(beginTxn())!.erpReference, isNull);
    });

    test('markApproved enqueues the ERP row atomically with the approval, '
        'built from the persisted record', () {
      final uuid = beginErpTxn();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
        erpPayload: (r) => {
          'ref': r.erpReference,
          'lines': r.items.length,
          'tendered': r.amountTendered,
        },
      );

      final rec = repo.findByUuid(uuid)!;
      expect(rec.status, TxnStatus.approved);
      expect(rec.erpStatus, ErpSyncStatus.pending);
      final row = repo.outboxFor(uuid, SyncDestination.erp)!;
      expect(row.status, OutboxStatus.pending);
      expect(jsonDecode(row.payloadJson), {
        'ref': 'K05260802000001',
        'lines': 2,
        'tendered': 100,
      });
      // finalize adds only the BE row — the ERP row isn't duplicated.
      recorder.finalize(
        uuid: uuid,
        now: t0,
        receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
      );
      expect(repo.pendingOutboxCount(), 2);
    });

    test('an unbuildable ERP payload still records the paid sale, parked as '
        'failed for staff', () {
      final uuid = beginErpTxn();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
        erpPayload: (_) => throw const ErpException(
            ErpFailureKind.data, 'item not mappable'),
      );

      final rec = repo.findByUuid(uuid)!;
      expect(rec.status, TxnStatus.approved, reason: 'the payment stands');
      expect(rec.erpStatus, ErpSyncStatus.failed);
      expect(rec.erpLastError, 'item not mappable');
      final row = repo.outboxFor(uuid, SyncDestination.erp)!;
      expect(row.status, OutboxStatus.failed);
      expect(row.lastError, 'item not mappable');
    });

    test('finalize records the SMS phone entered at the delivery step', () {
      final uuid = beginErpTxn();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
      );
      recorder.finalize(
        uuid: uuid,
        now: t0,
        receipt: const TxnReceiptSnapshot(
          delivery: TxnReceiptDelivery.sms,
          smsPhone: '0521234567',
        ),
      );
      final rec = repo.findByUuid(uuid)!;
      expect(rec.shopperPhone, '0521234567');
      expect(rec.phoneCaptureSource, PhoneCaptureSource.enteredForReceipt);
      expect(rec.piiConsent, isTrue);
    });
  });
}
