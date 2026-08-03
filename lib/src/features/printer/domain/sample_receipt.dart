import '../../group/domain/display_currency.dart';
import 'receipt_document.dart';

/// Builds a representative sample [ReceiptDocument] for the settings screen —
/// used both for the on-screen preview and the "print test receipt" action, so
/// what staff see matches what the printer emits.
///
/// [timestamp] is injected (rather than read from the clock) so the preview is
/// stable and the function stays pure/testable.
ReceiptDocument buildSampleReceipt({
  required DateTime timestamp,
  String storeName = 'Sample Store',
  String storeLocation = '',
  DisplayCurrency currency = DisplayCurrency.ils,
}) {
  const lines = [
    ReceiptLine(
        name: 'Cotton T-Shirt',
        variant: 'M · Black',
        barcode: '7290011234567',
        price: 49.90),
    ReceiptLine(
        name: 'Denim Jacket',
        variant: 'L · Blue',
        barcode: '7290011234574',
        price: 199.00),
    ReceiptLine(
        name: 'Canvas Tote Bag',
        variant: 'One Size',
        barcode: '7290011234581',
        price: 29.90),
  ];
  const subtotal = 49.90 + 199.00 + 29.90; // 278.80
  const discount = 27.88; // 10% member discount
  return ReceiptDocument(
    storeName: storeName,
    storeLocation: storeLocation,
    lines: lines,
    subtotal: subtotal,
    memberDiscount: discount,
    total: subtotal - discount,
    currency: currency,
    transactionId: 'TEST-0001',
    timestamp: timestamp,
  );
}
