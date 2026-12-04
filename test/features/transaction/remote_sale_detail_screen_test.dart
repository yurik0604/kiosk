import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/transaction/domain/remote_sale.dart';
import 'package:kiosk/src/features/transaction/presentation/remote_sale_detail_screen.dart';

RemoteSaleDetail sampleSale({Map<String, dynamic> erp = const {}}) =>
    RemoteSaleDetail.fromJson({
      'id': 3,
      'uuid': '4ead3dc1-c217-49d5-9609-a36aa69a9786',
      'receipt_number': 'K1-0000001',
      'status': 'completed',
      'currency': 'ILS',
      'subtotal': '1100.00',
      'discount_total': '40.75',
      'grand_total': '1059.25',
      'item_count': 2,
      'kiosk_name': 'kiosk1',
      'shopper_phone': '0543383969',
      'member_name': 'Yuri',
      'receipt_delivery': 'print',
      'approved_at': '2026-12-04T18:20:47Z',
      'erp': erp,
      'invoice_sms': {'status': 'not_requested'},
      'lines': [
        {
          'line_no': 0,
          'product_name': 'Beach flip-flops',
          'model': 'FF-21',
          'variant': 'M · red',
          'quantity': 1,
          'unit_price': '195.00',
          'discount': '9.75',
          'line_total': '185.25',
        },
        {
          'line_no': 1,
          'product_name': 'Jacket',
          'color_desc': 'Yellow',
          'size_desc': 'M',
          'quantity': 2,
          'unit_price': '437.00',
          'discount': '0',
          'line_total': '874.00',
        },
      ],
      'payments': [
        {
          'method': 'credit_card',
          'amount': '1059.25',
          'approved': true,
          'terminal_response': {
            'brand_name': 'VISA',
            'masked_pan': '458000******0000',
            'approval_number': '0123456',
            'installments': 1,
          },
        },
      ],
    });

Future<void> pumpScreen(WidgetTester tester, RemoteSaleDetail detail) async {
  tester.view.physicalSize = const Size(1200, 1920);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        remoteSaleDetailProvider.overrideWith((ref, id) async => detail),
      ],
      child: const MaterialApp(home: RemoteSaleDetailScreen(saleId: 3)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('leads with the total and the invoice, then items and payment', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      sampleSale(erp: {'status': 'posted', 'invoice_number': '201000410'}),
    );

    expect(find.text('K1-0000001'), findsOneWidget);
    expect(find.text('201000410'), findsOneWidget);
    expect(find.text('Posted'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Printed'), findsOneWidget);
    // Items: model and size/color on the line's second row.
    expect(find.text('FF-21 · M · red'), findsOneWidget);
    expect(find.text('Yellow · M · Qty 2'), findsOneWidget);
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Discounts'), findsOneWidget);
    // Payment: brand and last digits, the approval number up front.
    expect(find.text('VISA'), findsOneWidget);
    expect(find.text('•••• 0000'), findsOneWidget);
    expect(find.text('0123456'), findsOneWidget);
    // The terminal's full answer is folded away until asked for.
    expect(find.text('Masked pan'), findsNothing);
    await tester.ensureVisible(find.text('Terminal details'));
    await tester.tap(find.text('Terminal details'));
    await tester.pumpAndSettle();
    expect(find.text('Masked pan'), findsOneWidget);
  });

  testWidgets('a sale without an invoice yet shows a dash and its state', (
    tester,
  ) async {
    await pumpScreen(tester, sampleSale(erp: {'status': 'pending'}));

    expect(find.text('—'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
  });
}
