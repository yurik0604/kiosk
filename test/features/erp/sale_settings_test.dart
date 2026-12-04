import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/erp/data/erp_item_code_resolver.dart';
import 'package:kiosk/src/features/erp/domain/sale_settings.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/transaction/domain/transaction_enums.dart';

void main() {
  const json = {
    'erp': true,
    'invoice_sms': true,
    'tenders': ['credit_card'],
    'item_code_map': {'item_code': 'sku', 'default_size_code': '00'},
  };
  const noCodes = ErpItemSource(barcode: 'b', model: '', name: 'n', attrs: {});

  test('parses what the backend publishes', () {
    final s = SaleSettings.fromJson(json);
    expect(s.erp, isTrue);
    expect(s.invoiceSms, isTrue);
    expect(s.tenders, {TxnPaymentMethod.creditCard});
    expect(s.fieldMap?.itemCode, 'sku');
    expect(s.fieldMap?.colorCode, 'color_code', reason: 'default kept');
    expect(s.fieldMap?.defaultSizeCode, '00');
    expect(SaleSettings.fromJson(s.toJson()), s, reason: 'round-trips');
  });

  test('nothing published: no ERP, every tender, no pre-flight', () {
    final s = SaleSettings.fromJson(const {});
    expect(s, SaleSettings.none);
    expect(s.erp, isFalse);
    expect(s.supportsTender(TxnPaymentMethod.giftCard), isTrue);
    expect(s.preflight([noCodes]), isEmpty);
  });

  test('the tenders apply without an ERP too', () {
    final s = SaleSettings.fromJson({...json, 'erp': false});
    expect(s.supportsTender(TxnPaymentMethod.creditCard), isTrue);
    expect(s.supportsTender(TxnPaymentMethod.giftCard), isFalse);
    expect(s.preflight([noCodes]), isEmpty, reason: 'no ERP, no codes');
  });

  test('an ERP pre-flights items', () {
    final issues = SaleSettings.fromJson(json).preflight([
      const ErpItemSource(
        barcode: '1',
        model: 'M',
        name: 'ok',
        attrs: {'sku': 'A1', 'color': '002 Black', 'size': 'M'},
      ),
      const ErpItemSource(barcode: '2', model: 'M', name: 'no sku', attrs: {}),
    ]);
    expect(issues.single.barcode, '2');
    expect(issues.single.reason, ErpItemIssueReason.missingItemCode);
  });

  test('an ERP that maps no item codes never blocks a sale', () {
    final s = SaleSettings.fromJson({...json, 'item_code_map': {}});
    expect(s.resolver, isNull);
    expect(s.preflight([noCodes]), isEmpty);
    expect(SaleSettings.fromJson(s.toJson()), s, reason: 'round-trips');
  });

  test('Kiosk parses sale_settings', () {
    final kiosk = Kiosk.fromJson({
      'id': 3,
      'name': 'k',
      'slug': 'k',
      'sale_settings': json,
    });
    expect(kiosk.saleSettings.erp, isTrue);
    expect(Kiosk.fromJson(kiosk.toJson()), kiosk);
    expect(
      Kiosk.fromJson({'id': 3, 'name': 'k', 'slug': 'k'}).saleSettings,
      SaleSettings.none,
    );
  });

  test('Kiosk parses last_receipt_seq (0 when absent)', () {
    final kiosk = Kiosk.fromJson({
      'id': 3,
      'name': 'k',
      'slug': 'k',
      'last_receipt_seq': 41,
    });
    expect(kiosk.lastReceiptSeq, 41);
    expect(Kiosk.fromJson(kiosk.toJson()).lastReceiptSeq, 41);
    expect(
      Kiosk.fromJson({'id': 3, 'name': 'k', 'slug': 'k'}).lastReceiptSeq,
      0,
    );
  });
}
