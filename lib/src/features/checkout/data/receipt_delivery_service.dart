import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../printer/data/printer_controller.dart';
import '../../printer/data/receipt_printer.dart';
import '../../printer/domain/receipt_document.dart';

final Logger _log = Logger(
  printer: SimplePrinter(printTime: true, colors: false),
);

/// How the shopper chose to receive their documents.
enum ReceiptDelivery { print, sms }

/// The set of documents to deliver after a successful payment.
///
/// Carries the fully-resolved [ReceiptDocument] (itemized cart + store info),
/// assembled at checkout time, plus the SMS destination. Print delivery renders
/// [receipt] (and [exchangeSlip], if opted in) to the printer; SMS uses [phone].
class ReceiptJob {
  const ReceiptJob({
    required this.transactionId,
    required this.amount,
    required this.receipt,
    this.exchangeSlip,
    this.phone,
  });

  /// Reference of the approved payment, printed / referenced on the receipt.
  final String? transactionId;
  final double amount;

  /// The itemized payment receipt to print / send.
  final ReceiptDocument receipt;

  /// A price-less exchange slip to also produce, or null when not requested.
  final ReceiptDocument? exchangeSlip;

  /// Destination phone number for SMS delivery. Ignored for print.
  final String? phone;

  bool get includeExchangeSlip => exchangeSlip != null;
}

/// Delivers receipts (and optional exchange slips) either by printing at the
/// kiosk or by sending an SMS. An interface so the print backend (a real
/// LAN printer vs. a simulator) is chosen behind the seam at
/// [receiptDeliveryServiceProvider].
abstract class ReceiptDeliveryService {
  /// Prints the receipt (and exchange slip if requested). Completes when the
  /// print job finishes; throws on printer failure so the checkout error stage
  /// can offer a retry.
  Future<void> printDocuments(ReceiptJob job);

  /// Sends the receipt (and exchange slip if requested) by SMS to [job.phone].
  /// Completes when the message has been dispatched.
  Future<void> sendSms(ReceiptJob job);
}

/// Prints to a real LAN receipt printer via a [ReceiptPrinter] built by the
/// factory from the kiosk's `printer_config`. SMS remains simulated until a real
/// gateway is wired in.
class NetworkReceiptDeliveryService implements ReceiptDeliveryService {
  NetworkReceiptDeliveryService(this._printer);

  final ReceiptPrinter _printer;

  @override
  Future<void> printDocuments(ReceiptJob job) async {
    _log.i('Receipt: printing (exchangeSlip=${job.includeExchangeSlip}) '
        'for ${job.transactionId}');
    await _printer.printReceipt(job.receipt);
    final slip = job.exchangeSlip;
    if (slip != null) {
      await _printer.printReceipt(slip);
    }
    _log.d('Receipt: print complete');
  }

  @override
  Future<void> sendSms(ReceiptJob job) async {
    // SMS gateway not yet integrated — keep the simulated behavior.
    _log.i('Receipt: sending SMS to ${job.phone} '
        '(exchangeSlip=${job.includeExchangeSlip}) for ${job.transactionId}');
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    _log.d('Receipt: SMS sent');
  }
}

/// A simulated delivery service: a timed delay standing in for real hardware /
/// gateway calls, so the UI animation has something to await. Used when no
/// printer is configured for the kiosk.
class SimulatedReceiptDeliveryService implements ReceiptDeliveryService {
  const SimulatedReceiptDeliveryService();

  @override
  Future<void> printDocuments(ReceiptJob job) async {
    _log.i('Receipt: SIMULATED print '
        '(exchangeSlip=${job.includeExchangeSlip}) for ${job.transactionId}');
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    _log.d('Receipt: simulated print complete');
  }

  @override
  Future<void> sendSms(ReceiptJob job) async {
    _log.i('Receipt: SIMULATED SMS to ${job.phone} '
        '(exchangeSlip=${job.includeExchangeSlip}) for ${job.transactionId}');
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    _log.d('Receipt: simulated SMS sent');
  }
}

/// Resolves the delivery service from the active printer's runtime config
/// (owned by [printerControllerProvider], seeded from `kiosk.printer_config` on
/// boot and updatable from the settings screen): a real
/// [NetworkReceiptDeliveryService] when a printer is configured and enabled,
/// otherwise the [SimulatedReceiptDeliveryService]. Rebuilds when the printer
/// config changes.
final receiptDeliveryServiceProvider = Provider<ReceiptDeliveryService>((ref) {
  final printerState = ref.watch(printerControllerProvider);
  final config = printerState.config;

  if (config == null || !config.isConfigured) {
    return const SimulatedReceiptDeliveryService();
  }

  final printer = ref.read(receiptPrinterFactoryProvider).create(config);
  return NetworkReceiptDeliveryService(printer);
});
