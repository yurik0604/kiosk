/// Synqpay `Transaction` → the canonical card-approval record.
///
/// The backend's `pos/card_approval.py` defines the canonical keys every ERP
/// handler reads (approval_number, voucher_number, masked_pan, …). This maps
/// Synqpay's fields onto them and adds a few Synqpay-specific keys for audit
/// (shva_uid, rrn, the cardholder receipt). It copies an explicit list of
/// fields, never the whole object, so nothing the backend refuses as card data
/// can slip through: Synqpay only ever returns a masked PAN.
library;

/// `transactionStatus` values that mean the card was charged (money moved).
const synqpayChargedStatuses = {
  'AUTHORIZED',
  'CAPTURED',
  'SETTLED',
  'DEPOSITED',
};

/// `transactionStatus` values that mean no money moved (or it was returned).
const synqpayNotChargedStatuses = {'DECLINED', 'INFORMATIVE', 'VOIDED'};

/// Synqpay `creditTerms` → Shva credit-type code (the ERP's `credit_type`).
const _shvaCreditType = {
  'REGULAR': '1',
  'SPECIAL': '2',
  'IMMEDIATE': '3',
  'CREDIT': '6',
  'INSTALLMENTS': '8',
};

/// The canonical approval for a charged Synqpay [transaction].
/// [terminalName] comes from `getTerminalStatus` (the transaction has none).
Map<String, dynamic> synqpayApproval(
  Map<String, dynamic> transaction, {
  String? terminalName,
}) {
  final t = transaction;
  String? text(String key) {
    final value = t[key];
    if (value == null) return null;
    final s = '$value'.trim();
    return s.isEmpty ? null : s;
  }

  int? integer(String key) => t[key] is num ? (t[key] as num).toInt() : null;
  double? money(String key) =>
      t[key] is num ? (t[key] as num).toDouble() / 100 : null;

  final creditTerms = text('creditTerms');
  final installments = switch (creditTerms) {
    'INSTALLMENTS' => (integer('noOtherInstallmentPayments') ?? 0) + 1,
    'CREDIT' => integer('noCreditPayments') ?? 1,
    _ => 1,
  };

  final approval = <String, dynamic>{
    // Canonical keys (pos/card_approval.py CARD_APPROVAL_FIELDS).
    'approval_number': text('authorizationNumber'),
    'voucher_number': text('systemTraceNumber'),
    'masked_pan': text('maskedPan'),
    'brand_name': text('brandName') ?? text('cardName'),
    'issuer_code': text('issuer'),
    'acquirer_code': text('acquirer'),
    'credit_type': _shvaCreditType[creditTerms],
    'installments': installments,
    if (installments > 1) 'first_payment': money('firstPayment'),
    if (installments > 1) 'fixed_payment': money('otherPayment'),
    'terminal_number': text('terminalId'),
    'terminal_name': terminalName,
    'terminal_version': text('appVersion'),
    'approved_at': text('transactionTime'),
    'merchant_reference': text('referenceId'),
    'transaction_id': text('transactionId'),
    // Synqpay specifics, kept for audit and the card slip.
    'vendor': 'synqpay',
    'shva_uid': text('transactionId'),
    'rrn': text('rrn'),
    'transaction_status': text('transactionStatus'),
    'transaction_type': text('transactionType'),
    'credit_terms': creditTerms,
    'pan_entry_mode': text('panEntryMode'),
    'card_name': text('cardName'),
    'issuer_name': text('issuerName'),
    'acquirer_name': text('acquirerName'),
    'acquirer_business_number': text('acquirerBusinessNumber'),
    'terminal_no': integer('terminalNo'),
    'batch_no': text('batchNo'),
    'amount': money('amount'),
    'total_amount': money('totalAmount'),
    'currency': integer('currency'),
    'is_club': t['isClub'] is bool ? t['isClub'] : null,
    'is_prepaid': t['isPrepaid'] is bool ? t['isPrepaid'] : null,
    'is_debit_card': t['isDebitCard'] is bool ? t['isDebitCard'] : null,
    'cardholder_receipt': synqpayReceiptFields(t['cardHolderReceipt']),
  };
  approval.removeWhere((_, value) => value == null);
  return approval;
}

/// The receipt's fields in the terminal's order, `{id, key, value}` each —
/// Shva requires them printed unmodified and in this order. Null when absent.
List<Map<String, String>>? synqpayReceiptFields(Object? receipt) {
  if (receipt is! Map) return null;
  final fields = receipt['fields'];
  if (fields is! List) return null;
  return [
    for (final field in fields.whereType<Map>())
      {
        'id': '${field['id'] ?? ''}',
        'key': '${field['key'] ?? ''}',
        if (field['value'] != null) 'value': '${field['value']}',
      },
  ];
}
