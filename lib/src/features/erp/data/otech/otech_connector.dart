import '../../../../core/logging/app_logger.dart';
import '../../../transaction/domain/transaction_enums.dart';
import '../../../transaction/domain/txn_record.dart';
import '../../domain/erp_config.dart';
import '../../domain/erp_connector.dart';
import '../../domain/erp_failure.dart';
import '../erp_item_code_resolver.dart';
import 'otech_api_client.dart';
import 'otech_sale_mapper.dart';

final _log = AppLogger.instance;

/// [ErpConnector] for OTECH: records kiosk sales as invoice-receipts
/// (`doc_sug = "E"`) via `SaveSale`, and sends the official invoice SMS via
/// `SendInvoiceToEmail`.
class OtechConnector implements ErpConnector {
  OtechConnector({
    required ErpConfig config,
    required int kioskId,
    required OtechApiClient client,
  }) : _config = config,
       _kioskId = kioskId,
       _client = client,
       _mapper = OtechSaleMapper(config),
       _resolver = ErpItemCodeResolver(config.fieldMap);

  final ErpConfig _config;
  final int _kioskId;
  final OtechApiClient _client;
  final OtechSaleMapper _mapper;
  final ErpItemCodeResolver _resolver;

  /// Window around the sale date searched when reconciling a duplicate
  /// reference (covers midnight and clock skew).
  static const Duration _reconcileWindow = Duration(days: 2);

  @override
  bool get isEnabled => true;

  /// OTECH's SaveSale models card tenders only (`AshraiLst`); there is no
  /// gift-card / voucher tender in the spec.
  @override
  bool supportsTender(TxnPaymentMethod method) =>
      method == TxnPaymentMethod.creditCard;

  @override
  List<ErpItemIssue> preflight(Iterable<ErpItemSource> items) => [
    for (final item in items) ?_resolver.resolve(item).issue,
  ];

  @override
  String? get referencePrefix => _config.referencePrefixFor(_kioskId);

  @override
  Map<String, dynamic> buildSalePayload(TxnRecord record) =>
      _mapper.buildSaveSaleCommand(record);

  @override
  Future<String> postSale(Map<String, dynamic> payload) async {
    try {
      return await _client.saveSale(payload);
    } on ErpException catch (e) {
      if (e.kind != ErpFailureKind.duplicate) rethrow;
      return _reconcileDuplicate(payload, e);
    }
  }

  /// OTECH already holds a sale with this reference (a retry after an unknown
  /// outcome): find that document and report it as the result.
  Future<String> _reconcileDuplicate(
    Map<String, dynamic> payload,
    ErpException original,
  ) async {
    final reference = OtechSaleMapper.referenceOf(payload);
    final date = OtechSaleMapper.dateOf(payload) ?? DateTime.now();
    if (reference == null) throw original;
    final found = await _client.findDocumentsByReference(
      reference: reference,
      docSug: OtechSaleMapper.docSug,
      from: date.subtract(_reconcileWindow),
      to: date.add(_reconcileWindow),
    );
    if (found.isEmpty) {
      // Reported as duplicate but not findable — needs a human.
      throw ErpException(
        ErpFailureKind.data,
        'duplicate reference $reference not found: ${original.message}',
      );
    }
    _log.i('OTECH: reference $reference already saved as ${found.first}');
    return found.first;
  }

  @override
  bool get canSendInvoiceSms => _config.sendInvoiceSms;

  @override
  Future<void> sendInvoiceSms({
    required String documentNumber,
    required String phone,
  }) async {
    await _client.sendInvoice(
      docNum: documentNumber,
      docSug: OtechSaleMapper.docSug,
      phone: phone,
    );
  }
}
