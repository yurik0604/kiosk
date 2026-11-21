import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../erp/data/erp_providers.dart';
import '../../erp/data/erp_sync_service.dart';
import '../../erp/domain/erp_connector.dart';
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
    this.txnUuid,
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

  /// The persisted transaction this receipt belongs to (for ERP invoice SMS).
  final String? txnUuid;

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
    _log.i(
      'Receipt: printing (exchangeSlip=${job.includeExchangeSlip}) '
      'for ${job.transactionId}',
    );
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
    _log.i(
      'Receipt: sending SMS to ${job.phone} '
      '(exchangeSlip=${job.includeExchangeSlip}) for ${job.transactionId}',
    );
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
    _log.i(
      'Receipt: SIMULATED print '
      '(exchangeSlip=${job.includeExchangeSlip}) for ${job.transactionId}',
    );
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    _log.d('Receipt: simulated print complete');
  }

  @override
  Future<void> sendSms(ReceiptJob job) async {
    _log.i(
      'Receipt: SIMULATED SMS to ${job.phone} '
      '(exchangeSlip=${job.includeExchangeSlip}) for ${job.transactionId}',
    );
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    _log.d('Receipt: simulated SMS sent');
  }
}

/// Sends SMS receipts as the ERP's own invoice SMS (official document + PDF
/// link) on kiosks with an ERP; printing is delegated unchanged.
///
/// If the sale isn't in the ERP yet (it couldn't be posted at checkout), nothing
/// is sent now: finalize records SMS delivery and the phone, and the ERP sync
/// worker sends the invoice SMS as soon as the sale is posted. A failed send is
/// likewise retried by the worker (bounded).
class ErpInvoiceSmsDeliveryService implements ReceiptDeliveryService {
  ErpInvoiceSmsDeliveryService({
    required ReceiptDeliveryService inner,
    required ErpSyncService erpSync,
  }) : _inner = inner,
       _erpSync = erpSync;

  final ReceiptDeliveryService _inner;
  final ErpSyncService _erpSync;

  @override
  Future<void> printDocuments(ReceiptJob job) => _inner.printDocuments(job);

  @override
  Future<void> sendSms(ReceiptJob job) async {
    final uuid = job.txnUuid;
    final phone = job.phone;
    if (uuid == null || phone == null || phone.isEmpty) {
      return _inner.sendSms(job);
    }
    final sent = await _erpSync.sendInvoiceSms(uuid, phone: phone);
    _log.i(
      sent
          ? 'Receipt: ERP invoice SMS sent for $uuid'
          : 'Receipt: ERP invoice SMS for $uuid deferred to the sync worker',
    );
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

  final ReceiptDeliveryService base;
  if (config == null || !config.isConfigured) {
    base = const SimulatedReceiptDeliveryService();
  } else {
    final printer = ref.read(receiptPrinterFactoryProvider).create(config);
    base = NetworkReceiptDeliveryService(printer);
  }

  final ErpConnector erp = ref.watch(erpConnectorProvider);
  if (!erp.isEnabled || !erp.canSendInvoiceSms) return base;
  return ErpInvoiceSmsDeliveryService(
    inner: base,
    erpSync: ref.read(erpSyncServiceProvider),
  );
});
