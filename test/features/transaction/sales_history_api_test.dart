import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kiosk/src/features/erp/domain/erp_sync_status.dart';
import 'package:kiosk/src/features/transaction/data/sales_history_api.dart';

void main() {
  final asked = <Uri>[];
  late http.Response reply;

  SalesHistoryApi api() => SalesHistoryApi(
    get: (path) async {
      asked.add(Uri.parse(path));
      return reply;
    },
  );

  setUp(asked.clear);

  Map<String, dynamic> saleJson({int id = 7}) => {
    'id': id,
    'uuid': 'a6f0c1d2-0000-4000-8000-000000000007',
    'receipt_number': 'K12-0000042',
    'status': 'completed',
    'currency': 'ILS',
    'grand_total': '132.80',
    'item_count': 2,
    'shopper_phone': '0505588585',
    'receipt_delivery': 'sms',
    'approved_at': '2026-12-04T09:15:00Z',
    'completed_at': '2026-12-04T09:16:00Z',
    'erp': {'status': 'posted', 'invoice_number': '201000410'},
  };

  test('lists the latest sales, with the next page cursor', () async {
    reply = http.Response(
      jsonEncode({
        'next': 'https://api.example.com/acme/v1/sales/?cursor=cD0yMDI2&x=1',
        'results': [saleJson()],
      }),
      200,
    );

    final page = await api().list();

    expect(asked.single.path, 'v1/sales/');
    expect(asked.single.queryParameters, isEmpty, reason: 'last 30 days');
    expect(page.nextCursor, 'cD0yMDI2');
    final sale = page.items.single;
    expect(sale.receiptNumber, 'K12-0000042');
    expect(sale.grandTotal, 132.80);
    expect(sale.itemCount, 2);
    expect(sale.erpStatus, ErpSyncStatus.posted);
    expect(sale.invoiceNumber, '201000410');
  });

  test('a search looks back a year; an EPC search filters by tag', () async {
    reply = http.Response(jsonEncode({'next': null, 'results': []}), 200);
    final now = DateTime.utc(2026, 12, 4);

    final page = await api().list(search: ' 0505588 ', now: now);
    await api().list(search: 'E280119', byEpc: true, now: now, cursor: 'c2');

    expect(page.nextCursor, isNull);
    expect(asked[0].queryParameters, {
      'search': '0505588',
      'approved_at_gte': '2025-12-04T00:00:00.000Z',
    });
    expect(asked[1].queryParameters, {
      'epc': 'E280119',
      'approved_at_gte': '2025-12-04T00:00:00.000Z',
      'cursor': 'c2',
    });
  });

  test('reads one sale with its items and payments', () async {
    reply = http.Response(
      jsonEncode({
        ...saleJson(),
        'lines': [
          {
            'line_no': 0,
            'product_name': 'Leggings',
            'quantity': 1,
            'unit_price': '89.90',
            'discount': '4.50',
            'line_total': '85.40',
          },
        ],
        'payments': [
          {
            'method': 'credit_card',
            'amount': '132.80',
            'approved': true,
            'terminal_response': {'approval_number': '0123456'},
          },
        ],
      }),
      200,
    );

    final detail = await api().detail(7);

    expect(asked.single.path, 'v1/sales/7/');
    expect(detail.lines.single.lineTotal, 85.40);
    expect(
      detail.payments.single.terminalResponse['approval_number'],
      '0123456',
    );
  });

  test('a refused login is told apart from an unreachable server', () async {
    reply = http.Response('{"code": "FORBIDDEN"}', 403);
    await expectLater(
      api().list(),
      throwsA(
        isA<SalesHistoryException>()
            .having((e) => e.refused, 'refused', isTrue)
            .having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
    reply = http.Response('oops', 503);
    await expectLater(
      api().list(),
      throwsA(
        isA<SalesHistoryException>().having(
          (e) => e.refused,
          'refused',
          isFalse,
        ),
      ),
    );
  });

  test('a server error or an unreadable answer is reported', () async {
    reply = http.Response('oops', 503);
    await expectLater(api().list(), throwsA(isA<SalesHistoryException>()));
    reply = http.Response('not json', 200);
    await expectLater(api().detail(1), throwsA(isA<SalesHistoryException>()));
  });
}
