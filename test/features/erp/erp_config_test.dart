import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/erp/domain/erp_config.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';

void main() {
  const fullJson = {
    'vendor': 'otech',
    'enabled': true,
    'base_url': 'https://api.otech.co.il:21443/webservice',
    'username': 'kiosk-user',
    'password': 's3cret',
    'cash_account': 13,
    'warehouse': '01',
    'vat_pct': 18,
    'sales_code': '7',
    'reference_prefix': 'K05',
    'send_invoice_sms': false,
    'timeout_seconds': 8,
    'field_map': {'item_code': 'sku', 'default_size_code': '00'},
  };

  test('parses a complete OTECH config', () {
    final c = ErpConfig.fromJson(fullJson);
    expect(c.vendor, ErpVendor.otech);
    expect(c.isConfigured, isTrue);
    expect(c.cashAccount, 13);
    expect(c.warehouse, '01');
    expect(c.vatPct, 18);
    expect(c.salesCode, 7);
    expect(c.sendInvoiceSms, isFalse);
    expect(c.timeout, const Duration(seconds: 8));
    expect(c.fieldMap.itemCode, 'sku');
    expect(c.fieldMap.colorCode, 'color_code', reason: 'default kept');
    expect(c.fieldMap.defaultSizeCode, '00');
    expect(ErpConfig.fromJson(c.toJson()), c, reason: 'round-trips');
  });

  test('absent / empty config means no ERP', () {
    final c = ErpConfig.fromJson(const {});
    expect(c.vendor, ErpVendor.none);
    expect(c.isConfigured, isFalse);
  });

  test('VAT is required (never assumed) but 0 is valid (Eilat)', () {
    final noVat = Map<String, dynamic>.of(fullJson)..remove('vat_pct');
    expect(ErpConfig.fromJson(noVat).isConfigured, isFalse);
    final zeroVat = Map<String, dynamic>.of(fullJson)..['vat_pct'] = 0;
    expect(ErpConfig.fromJson(zeroVat).isConfigured, isTrue);
  });

  test('missing credentials, account or an over-long warehouse are not '
      'configured', () {
    for (final change in <void Function(Map<String, dynamic>)>[
      (m) => m.remove('password'),
      (m) => m.remove('cash_account'),
      (m) => m['warehouse'] = '0001',
      (m) => m['enabled'] = false,
    ]) {
      final json = Map<String, dynamic>.of(fullJson);
      change(json);
      expect(ErpConfig.fromJson(json).isConfigured, isFalse, reason: '$json');
    }
  });

  test('reference prefix defaults to the zero-padded kiosk id, max 3 chars',
      () {
    final noPrefix = ErpConfig.fromJson(
        Map<String, dynamic>.of(fullJson)..remove('reference_prefix'));
    expect(noPrefix.referencePrefixFor(5), '005');
    expect(noPrefix.referencePrefixFor(1234), isNull);
    expect(ErpConfig.fromJson(fullJson).referencePrefixFor(1234), 'K05');
  });

  test('toString never contains the credentials', () {
    final text = ErpConfig.fromJson(fullJson).toString();
    expect(text, isNot(contains('s3cret')));
    expect(text, isNot(contains('kiosk-user')));
  });

  test('Kiosk parses erp_config and defaults to no ERP when absent', () {
    final base = {'id': 3, 'name': 'k', 'slug': 'k'};
    expect(Kiosk.fromJson(base).erpConfig.vendor, ErpVendor.none);
    final kiosk = Kiosk.fromJson({...base, 'erp_config': fullJson});
    expect(kiosk.erpConfig.isConfigured, isTrue);
    expect(Kiosk.fromJson(kiosk.toJson()), kiosk);
  });
}
