import '../../transaction/domain/transaction_enums.dart';
import '../../transaction/domain/txn_record.dart';
import '../data/erp_item_code_resolver.dart';

/// Vendor-neutral seam between the kiosk's checkout / transaction pipeline and
/// a customer ERP. One implementation per vendor (OTECH today), plus
/// [NoopErpConnector] for kiosks without an ERP — which keeps the checkout
/// behaving exactly as it did before the integration.
///
/// The payment itself is cleared by the external EMV terminal; the connector
/// only records the already-paid sale (with its card tender) in the ERP and
/// returns the ERP's document (invoice) number.
abstract interface class ErpConnector {
  /// Whether sales are posted to an ERP at all.
  bool get isEnabled;

  /// Whether the ERP can record a tender of this method. Unsupported methods
  /// are hidden at checkout so the shopper can't pay with something the ERP
  /// would reject after the money is taken.
  bool supportsTender(TxnPaymentMethod method);

  /// Local, synchronous pre-flight run BEFORE the card is charged: the items
  /// whose ERP codes can't be resolved from the local catalog. Empty → OK.
  List<ErpItemIssue> preflight(Iterable<ErpItemSource> items);

  /// Per-kiosk prefix for the ERP sale reference, or null when disabled /
  /// misconfigured.
  String? get referencePrefix;

  /// Builds the vendor request for an approved [record]. Contains NO
  /// credentials — they are injected at send time — so the result can be
  /// persisted in the outbox. Throws `ErpException(data)` when the record
  /// can't be expressed (unresolvable item, unsupported tender, bad totals).
  Map<String, dynamic> buildSalePayload(TxnRecord record);

  /// Posts a payload from [buildSalePayload]; returns the ERP document number.
  /// Idempotent on the payload's sale reference. Throws `ErpException`.
  Future<String> postSale(Map<String, dynamic> payload);

  /// Whether SMS receipts should be sent as the ERP's own invoice SMS.
  bool get canSendInvoiceSms;

  /// Sends the ERP invoice [documentNumber] by SMS to [phone]. Throws
  /// `ErpException`.
  Future<void> sendInvoiceSms({
    required String documentNumber,
    required String phone,
  });
}

/// The connector for kiosks with no ERP integration.
class NoopErpConnector implements ErpConnector {
  const NoopErpConnector();

  @override
  bool get isEnabled => false;

  @override
  bool supportsTender(TxnPaymentMethod method) => true;

  @override
  List<ErpItemIssue> preflight(Iterable<ErpItemSource> items) => const [];

  @override
  String? get referencePrefix => null;

  @override
  Map<String, dynamic> buildSalePayload(TxnRecord record) =>
      throw StateError('No ERP configured');

  @override
  Future<String> postSale(Map<String, dynamic> payload) =>
      Future.error(StateError('No ERP configured'));

  @override
  bool get canSendInvoiceSms => false;

  @override
  Future<void> sendInvoiceSms({
    required String documentNumber,
    required String phone,
  }) => Future.error(StateError('No ERP configured'));
}
