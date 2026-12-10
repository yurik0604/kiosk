import '../../group/domain/display_currency.dart';
import 'receipt_document.dart';
import 'receipt_language.dart';

const _sampleLines = [
  ReceiptLine(
    name: 'Cotton T-Shirt',
    variant: 'M · Black',
    barcode: '7290011234567',
    price: 49.90,
  ),
  ReceiptLine(
    name: 'Denim Jacket',
    variant: 'L · Blue',
    barcode: '7290011234574',
    price: 199.00,
  ),
  ReceiptLine(
    name: 'Canvas Tote Bag',
    variant: 'One Size',
    barcode: '7290011234581',
    price: 29.90,
  ),
];

/// The same items as a Hebrew catalog names them.
const _sampleLinesHebrew = [
  ReceiptLine(
    name: 'חולצת טריקו כותנה',
    variant: 'M · שחור',
    barcode: '7290011234567',
    price: 49.90,
  ),
  ReceiptLine(
    name: 'ז׳קט ג׳ינס',
    variant: 'L · כחול',
    barcode: '7290011234574',
    price: 199.00,
  ),
  ReceiptLine(
    name: 'תיק בד',
    variant: 'מידה אחת',
    barcode: '7290011234581',
    price: 29.90,
  ),
];

const _sampleSubtotal = 49.90 + 199.00 + 29.90; // 278.80
const _sampleDiscount = 27.88; // 10% member discount

/// What the sample receipt charges, so a caller can build its [ReceiptPayment]
/// (e.g. a demo card approval) for the same amount.
const double sampleReceiptTotal = _sampleSubtotal - _sampleDiscount;

/// Builds a representative sample [ReceiptDocument] for the settings screen —
/// used both for the on-screen preview and the "print test receipt" action, so
/// what staff see matches what the printer emits.
///
/// [timestamp] is injected (rather than read from the clock) so the preview is
/// stable and the function stays pure/testable. [payment] is the payment
/// block to show; it should pay [sampleReceiptTotal].
ReceiptDocument buildSampleReceipt({
  required DateTime timestamp,
  String storeName = 'Sample Store',
  String storeLocation = '',
  DisplayCurrency currency = DisplayCurrency.ils,
  String? receiptNumber,
  ReceiptPayment? payment,
  ReceiptLanguage language = ReceiptLanguage.english,
}) {
  return ReceiptDocument(
    storeName: storeName,
    storeLocation: storeLocation,
    lines: language == ReceiptLanguage.hebrew
        ? _sampleLinesHebrew
        : _sampleLines,
    subtotal: _sampleSubtotal,
    memberDiscount: _sampleDiscount,
    total: sampleReceiptTotal,
    currency: currency,
    transactionId: 'TEST-0001',
    receiptNumber: receiptNumber,
    timestamp: timestamp,
    payment: payment,
    language: language,
  );
}
