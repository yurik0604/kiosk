import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/erp/domain/erp_sync_status.dart';
import 'package:kiosk/src/features/transaction/data/receipt_number_service.dart';
import 'package:kiosk/src/features/transaction/data/sale_payload.dart';
import 'package:kiosk/src/features/transaction/data/transaction_recorder.dart';
import 'package:kiosk/src/features/transaction/data/transaction_query_controller.dart';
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

  void approve(String uuid, {double amount = 100}) => recorder.markApproved(
        uuid: uuid,
        now: t0.add(const Duration(minutes: 3)),
        payments: [
          TxnPaymentSnapshot(
            method: TxnPaymentMethod.creditCard,
            amount: amount,
            currencyCode: 'ILS',
            approved: true,
          ),
        ],
      );

  test('begin persists a pending record with lines and no receipt number yet',
      () {
    final uuid = beginTxn();

    final rec = repo.findByUuid(uuid)!;
    expect(rec.status, TxnStatus.pending);
    expect(rec.items, hasLength(2));
    expect(rec.items.map((i) => i.epc), containsAll(['EPC-A', 'EPC-B']));
    expect(rec.receiptNumber, isEmpty);
    expect(rec.displayReference, uuid.substring(0, 8).toUpperCase());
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
    expect(rec.receiptNumber, 'K3-0000001');
    expect(rec.displayReference, 'K3-0000001');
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
    final json = jsonEncode(SalePayload.build(rec)).toLowerCase();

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
    expect(rec.receiptNumber, isEmpty);
    expect(repo.pendingOutboxCount(), 0);
  });

  test('a declined attempt takes no receipt number: no gap in the series', () {
    final declined = beginTxn();
    recorder.markFailed(uuid: declined, reason: 'Card declined', now: t0);
    final paid = beginTxn();
    approve(paid);

    expect(repo.findByUuid(paid)!.receiptNumber, 'K3-0000001');
  });

  test('approving twice keeps the first receipt number', () {
    final uuid = beginTxn();
    approve(uuid);
    approve(uuid);

    expect(repo.findByUuid(uuid)!.receiptNumber, 'K3-0000001');
  });

  group('lookups', () {
    test('findByReceiptNumber / findByPhone / findByEpc resolve the record',
        () {
      final uuid = beginTxn(phone: '0543383969');
      expect(repo.findByReceiptNumber(''), isNull);
      approve(uuid);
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
      approve(uuid);
      final rec = repo.findByUuid(uuid)!;

      // by phone substring
      final byPhone = repo.page(search: '43383');
      expect(byPhone.items.map((r) => r.uuid), contains(uuid));
      expect(byPhone.totalCount, 1);

      // by receipt number substring, mixed case
      final byReceipt = repo.page(search: rec.receiptNumber.toUpperCase());
      expect(byReceipt.items.map((r) => r.uuid), contains(uuid));

      // an unapproved attempt by its short reference
      final attempt = beginTxn();
      final short = repo.findByUuid(attempt)!.displayReference;
      expect(repo.page(search: short).items.map((r) => r.uuid), [attempt]);
      expect(repo.page(search: short).totalCount, 1);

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

    test('the search box finds a sale by a sold tag EPC', () async {
      final container = ProviderContainer(
        overrides: [transactionRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      const tag = 'E2801190A5020068D7C1AB12';
      beginTxn(phone: '0500000011'); // a sale without the tag
      final uuid = recorder.begin(
        context: context(phone: '0500000010'),
        lines: const [
          TxnLineSnapshot(
            epc: tag,
            barcode: '333',
            productName: 'Socks',
            unitPrice: 20,
            lineTotal: 20,
          ),
        ],
        totals: const TxnTotalsSnapshot(subtotal: 20, grandTotal: 20),
        sessionStartedAt: t0,
        now: t0.add(const Duration(minutes: 4)),
      );
      final controller = container.read(
        transactionQueryControllerProvider.notifier,
      );

      await controller.setQuery(tag);
      expect(
        container
            .read(transactionQueryControllerProvider)
            .results
            .map((r) => r.uuid),
        [uuid],
      );
    });
  });

  group('unsynced badge count — pendingTransactionCount()', () {
    test('one sale is one report row, re-armed rather than duplicated', () {
      final uuid = beginTxn(phone: '0543383969');
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
      );
      expect(repo.pendingOutboxCount(), 1);
      recorder.finalize(
        uuid: uuid,
        now: t0,
        receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
      );
      expect(repo.pendingOutboxCount(), 1);
      expect(repo.pendingTransactionCount(), 1);
    });

    test('two finalized sales count as two unsynced transactions', () {
      for (final phone in ['0500000001', '0500000002']) {
        final uuid = beginTxn(phone: phone);
        recorder.markApproved(
          uuid: uuid,
          now: t0,
          payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
        );
        recorder.finalize(
          uuid: uuid,
          now: t0,
          receipt: const TxnReceiptSnapshot(delivery: TxnReceiptDelivery.print),
        );
      }
      expect(repo.pendingOutboxCount(), 2);
      expect(repo.pendingTransactionCount(), 2);
    });
  });

  group('receipt numbers', () {
    test('count up by one in the kiosk till series', () {
      final service = container.read(receiptNumberServiceProvider);
      expect(service.next(kioskId: 12), 'K12-0000001');
      expect(service.next(kioskId: 12), 'K12-0000002');
      expect(service.next(kioskId: 12), 'K12-0000003');
    });

    test('never restart and are independent per kiosk', () {
      final service = container.read(receiptNumberServiceProvider);
      expect(service.next(kioskId: 12), 'K12-0000001');
      expect(service.next(kioskId: 9), 'K9-0000001');
      expect(service.next(kioskId: 12), 'K12-0000002');
    });

    test('continue across service instances (restart)', () {
      container.read(receiptNumberServiceProvider).next(kioskId: 12);
      final restarted = ReceiptNumberService(
        container.read(objectBoxProvider),
      );
      expect(restarted.next(kioskId: 12), 'K12-0000002');
    });

    test('continue above the backend count after a wipe, never go back', () {
      final service = container.read(receiptNumberServiceProvider);
      expect(service.ensureAbove(kioskId: 12, seq: 41), isTrue);
      expect(service.next(kioskId: 12), 'K12-0000042');

      // An older (lower) backend count never lowers the counter.
      expect(service.ensureAbove(kioskId: 12, seq: 10), isFalse);
      expect(service.next(kioskId: 12), 'K12-0000043');

      // Nothing to do without a kiosk or a count.
      expect(service.ensureAbove(kioskId: 0, seq: 5), isFalse);
      expect(service.ensureAbove(kioskId: 12, seq: 0), isFalse);
    });

    test('fit a 15-character ERP reference for 6-digit kiosk ids', () {
      expect(
        ReceiptNumberService.format(kioskId: 999999, seq: 1).length,
        lessThanOrEqualTo(15),
      );
      expect(
        ReceiptNumberService.format(kioskId: 4, seq: 12345678),
        'K4-12345678',
      );
    });
  });

  group('sale report', () {
    String beginWithCodes() => recorder.begin(
      context: const TxnContextSnapshot(
        kioskId: 3,
        kioskSlug: 'kiosk5',
        currencyCode: 'ILS',
        memberDiscountPct: 5,
      ),
      lines: const [
        TxnLineSnapshot(
          epc: 'EPC-1',
          barcode: '7290001064610',
          productName: 'Leggings',
          model: '3610232',
          attrsJson: '{"color":"002 Black","size":"6-12M"}',
          erpCodes: TxnLineErpCodes(
            itemCode: '3610232',
            colorCode: '002',
            colorDesc: 'Black',
            sizeCode: '6-12M',
            sizeDesc: '6-12M',
          ),
          unitPrice: 89.9,
          lineDiscount: 4.5,
          lineTotal: 85.4,
        ),
      ],
      totals: const TxnTotalsSnapshot(
        subtotal: 89.9,
        memberDiscountAmount: 4.5,
        grandTotal: 85.4,
      ),
      sessionStartedAt: t0,
      now: t0,
    );

    test('markApproved queues the report atomically with the approval', () {
      final uuid = beginWithCodes();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [
          TxnPaymentSnapshot(
            method: TxnPaymentMethod.creditCard,
            amount: 85.4,
            approved: true,
            terminalResponseJson: '{"approval_number":"0123456"}',
          ),
        ],
        erpExpected: true,
      );

      final rec = repo.findByUuid(uuid)!;
      expect(rec.status, TxnStatus.approved);
      expect(rec.erpStatus, ErpSyncStatus.pending);
      final row = repo.outboxFor(uuid, SyncDestination.beServer)!;
      expect(row.status, OutboxStatus.pending);
      final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      expect(payload['uuid'], uuid);
      expect(payload['status'], 'approved');
      expect(payload['grand_total'], '85.40');
      expect(payload['subtotal'], '89.90');
      expect(payload['discount_total'], '4.50');
      final line = (payload['lines'] as List).single as Map<String, dynamic>;
      expect(line['line_total'], '85.40');
      expect(line['discount_pct'], '5.00');
      expect(line['erp_codes'], {
        'item_code': '3610232',
        'color_code': '002',
        'color_desc': 'Black',
        'size_code': '6-12M',
        'size_desc': '6-12M',
      });
      final payment = (payload['payments'] as List).single as Map;
      expect(payment['method'], 'credit_card');
      expect(payment['amount'], '85.40');
      expect(payment['terminal_response'], {'approval_number': '0123456'});
      expect(repo.outboxFor(uuid, SyncDestination.erp), isNull);
    });

    test('without an ERP the sale is still reported, ERP not required', () {
      final uuid = beginTxn();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 100, approved: true)],
      );
      expect(repo.findByUuid(uuid)!.erpStatus, ErpSyncStatus.notRequired);
      expect(repo.outboxFor(uuid, SyncDestination.beServer), isNotNull);
    });

    test('finalize re-arms the same row with the final state', () {
      final uuid = beginWithCodes();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 85.4, approved: true)],
      );
      final row = repo.outboxFor(uuid, SyncDestination.beServer)!
        ..status = OutboxStatus.synced;
      repo.putOutbox(row);

      recorder.finalize(
        uuid: uuid,
        now: t0.add(const Duration(minutes: 1)),
        receipt: const TxnReceiptSnapshot(
          delivery: TxnReceiptDelivery.sms,
          smsPhone: '0521234567',
        ),
      );

      final rearmed = repo.outboxFor(uuid, SyncDestination.beServer)!;
      expect(rearmed.id, row.id);
      expect(rearmed.status, OutboxStatus.pending);
      final payload = jsonDecode(rearmed.payloadJson) as Map<String, dynamic>;
      expect(payload['status'], 'completed');
      expect(payload['receipt_delivery'], 'sms');
      expect(payload['sms_phone'], '0521234567');
      expect(payload['completed_at'], isNotNull);
    });

    test('finalize records the SMS phone entered at the delivery step', () {
      final uuid = beginWithCodes();
      recorder.markApproved(
        uuid: uuid,
        now: t0,
        payments: const [TxnPaymentSnapshot(amount: 85.4, approved: true)],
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
