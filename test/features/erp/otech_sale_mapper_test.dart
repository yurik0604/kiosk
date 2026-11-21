import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/erp/data/otech/otech_sale_mapper.dart';
import 'package:kiosk/src/features/erp/domain/erp_config.dart';
import 'package:kiosk/src/features/erp/domain/erp_failure.dart';
import 'package:kiosk/src/features/transaction/data/transaction_recorder.dart';
import 'package:kiosk/src/features/transaction/data/transaction_repository.dart';
import 'package:kiosk/src/features/transaction/domain/transaction_enums.dart';
import 'package:kiosk/src/features/transaction/domain/txn_record.dart';
import 'package:kiosk/src/features/transaction/domain/txn_snapshot.dart';

import '../transaction/transaction_test_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late void Function() dispose;
  late TransactionRecorder recorder;
  late TransactionRepository repo;

  setUp(() async {
    final test = await openTestObjectBox('otech_mapper');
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

  const config = ErpConfig(
    vendor: ErpVendor.otech,
    enabled: true,
    username: 'u',
    password: 'p',
    cashAccount: 13,
    warehouse: '01',
    vatPct: 18,
    salesCode: 7,
  );

  final approvedAt = DateTime(2026, 8, 2, 11, 19, 18);

  /// Two lines (89.90 and 49.90) with a 5% member discount, rounded per line
  /// to agorot the way the session computes it (4.50 and 2.50).
  TxnRecord approvedSale({
    List<TxnPaymentSnapshot>? payments,
    String colorAttr = '002 שחור',
  }) {
    final uuid = recorder.begin(
      context: const TxnContextSnapshot(
        kioskId: 3,
        kioskSlug: 'kiosk5',
        currencyCode: 'ILS',
        memberId: 'm1',
        memberFullName: 'Test Member',
        memberDiscountPct: 5,
        shopperPhone: '0505588585',
        erpReferencePrefix: 'K05',
      ),
      lines: [
        TxnLineSnapshot(
          epc: 'EPC-1',
          barcode: '7290001064610',
          productName: 'טייץ ארוך בייסיק',
          model: '3610232',
          attrsJson: jsonEncode({'color': colorAttr, 'size': '6-12M'}),
          unitPrice: 89.9,
          lineDiscount: 4.5,
          lineTotal: 85.4,
        ),
        TxnLineSnapshot(
          epc: 'EPC-2',
          barcode: '7290001035382',
          productName: 'חולצה שרוול ארוך עם פרחים קרושט',
          model: '3612097',
          attrsJson: jsonEncode({'color_code': '7', 'color': 'שמנת', 'size': '6-7Y'}),
          unitPrice: 49.9,
          lineDiscount: 2.5,
          lineTotal: 47.4,
        ),
      ],
      totals: const TxnTotalsSnapshot(
        subtotal: 139.8,
        memberDiscountAmount: 7,
        grandTotal: 132.8,
      ),
      sessionStartedAt: approvedAt,
      now: approvedAt,
    );
    recorder.markApproved(
      uuid: uuid,
      now: approvedAt,
      payments: payments ??
          [
            TxnPaymentSnapshot(
              method: TxnPaymentMethod.creditCard,
              amount: 132.8,
              currencyCode: 'ILS',
              approved: true,
              terminalResponseJson: jsonEncode({
                'approval_number': '0123456',
                'voucher_number': 42,
                'masked_pan': '458000******0000',
                'issuer_code': '2',
                'acquirer_code': '6',
                'brand_name': 'VISA',
                'credit_type': '1',
                'installments': 1,
                'terminal_number': '0882001',
              }),
            ),
          ],
    );
    return repo.findByUuid(uuid)!;
  }

  Map<String, dynamic> build(TxnRecord r) =>
      OtechSaleMapper(config).buildSaveSaleCommand(r);

  test('paid-mode envelope: CreditPaid, empty Shva list, unique reference', () {
    final cmd = build(approvedSale());
    expect(cmd['CreditPaid'], isTrue);
    expect(cmd['UniqueDocAsm'], isTrue);
    expect(cmd['SaveForShvaLst'], isEmpty);
    expect(cmd.containsKey('UserName'), isFalse, reason: 'no credentials');
    expect(cmd.containsKey('Password'), isFalse);
    expect(OtechSaleMapper.referenceOf(cmd), 'K05260802000001');
  });

  test('document totals add up exactly, with VAT split from the gross', () {
    final cmd = build(approvedSale());
    final t = cmd['SaveSaleDetailsCommand']['Tehuda'] as Map<String, dynamic>;
    expect(t['doc_sug'], 'E');
    expect(t['doc_num_lak'], 13);
    expect(t['doc_mach'], '01');
    expect(t['doc_asm'], 'K05260802000001');
    expect(t['doc_hearot'], startsWith('kiosk5-20260802-'));
    expect(t['doc_tot_bruto_with_maam'], 139.8);
    expect(t['doc_sum_han'], 7.0);
    expect(t['doc_pay_sum'], 132.8);
    // 132.80 * 18 / 118 = 20.257… → 20.26; net = 112.54.
    expect(t['doc_maam'], 20.26);
    expect(t['doc_tot_items'], 112.54);
    expect(t['doc_ahuz_maam'], 18);
    expect(t['doc_tot_qnt'], 2.0);
    expect(t['doc_colel_maam'], isTrue);
    expect(t['doc_kod_sales'], 7);
    expect(t['doc_lak_name'], 'Test Member');
    expect(t['doc_tel_1'], '0505588585');
  });

  test('document date carries the local UTC offset', () {
    final t = build(approvedSale())['SaveSaleDetailsCommand']['Tehuda'];
    expect(
      t['doc_date'],
      OtechSaleMapper.formatIsoWithOffset(approvedAt),
    );
    expect(t['doc_date'], matches(RegExp(r'^2026-08-02T11:19:18[+-]\d\d:\d\d$')));
  });

  test('item lines carry resolved codes and per-line amounts', () {
    final items = build(approvedSale())['SaveSaleDetailsCommand']['Items']
        as List<dynamic>;
    expect(items, hasLength(2));
    final first = items[0] as Map<String, dynamic>;
    expect(first['itm_num'], 0);
    expect(first['itm_parit'], '3610232');
    expect(first['itm_zeva'], '002');
    expect(first['itm_zeva_desc'], 'שחור');
    expect(first['itm_godel'], '6-12M');
    expect(first['itm_mach'], '01');
    expect(first['itm_unit_price'], 89.9);
    expect(first['itm_han'], 4.5);
    expect(first['itm_ahuz_han'], 5);
    expect(first['itm_total'], 85.4);
    expect(first['itm_colel_maam'], '1');
    final second = items[1] as Map<String, dynamic>;
    expect(second['itm_num'], 1);
    expect(second['itm_zeva'], '7');
    expect(second['itm_zeva_desc'], 'שמנת');
    expect((second['itm_teur_par'] as String).length, lessThanOrEqualTo(35));
    final sum = items.fold<double>(
        0, (s, i) => s + ((i as Map)['itm_total'] as num).toDouble());
    expect(sum, closeTo(132.8, 1e-9));
  });

  test('card approval maps to AshraiLst without card data beyond the mask', () {
    final ashrai = build(approvedSale())['SaveSaleDetailsCommand']['AshraiLst']
        as List<dynamic>;
    expect(ashrai, hasLength(1));
    final a = ashrai.single as Map<String, dynamic>;
    expect(a['ash_sum'], 132.8);
    expect(a['ash_num_ishur'], '0123456');
    expect(a['ash_num_sovar'], 42);
    expect(a['ash_num_card'], '458000******0000');
    expect(a['ash_card_mnpik'], '2');
    expect(a['ash_sug_card'], '6');
    expect(a['ash_sug_ash'], '1');
    expect(a['ash_num_tash'], 1);
    expect(a['Ash_sug_hiyuv'], '0');
    expect(a['ash_mat'], '1');
    expect(a['ash_masof_number'], '0882001');
    expect(a.containsKey('ash_tash_1'), isFalse);
  });

  test('a gift-card tender is rejected (OTECH has no such tender)', () {
    final r = approvedSale(payments: const [
      TxnPaymentSnapshot(
        method: TxnPaymentMethod.giftCard,
        amount: 132.8,
        approved: true,
      ),
    ]);
    expect(
      () => build(r),
      throwsA(isA<ErpException>()
          .having((e) => e.kind, 'kind', ErpFailureKind.data)),
    );
  });

  test('tender ≠ lines total is rejected', () {
    final r = approvedSale(payments: const [
      TxnPaymentSnapshot(
        method: TxnPaymentMethod.creditCard,
        amount: 130,
        approved: true,
      ),
    ]);
    expect(() => build(r), throwsA(isA<ErpException>()));
  });

  test('an item without a resolvable color code is rejected', () {
    final r = approvedSale(colorAttr: 'Black');
    expect(
      () => build(r),
      throwsA(isA<ErpException>()
          .having((e) => e.message, 'message', contains('missingColor'))),
    );
  });
}
