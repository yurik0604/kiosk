/// The approval data an external EMV payment terminal returns for one card
/// charge — the fields an ERP needs to record an already-cleared card tender.
///
/// Contains NO prohibited card data: never the full PAN, CVV, track data or PIN.
/// [maskedPan] is the masked number / last four digits the terminal prints on
/// its own slip.
///
/// The terminal SDK's raw response is stored verbatim in
/// `TxnPayment.terminalResponseJson`. Each terminal adapter normalizes its own
/// response into the canonical keys parsed by [CardApproval.fromTerminalResponse]
/// (listed in [canonicalKeys]); the simulator emits them directly.
class CardApproval {
  const CardApproval({
    this.approvalNumber,
    this.voucherNumber,
    this.maskedPan,
    this.issuerCode,
    this.acquirerCode,
    this.issuerBankCode,
    this.brandName,
    this.creditType,
    this.installments,
    this.firstPayment,
    this.fixedPayment,
    this.terminalNumber,
    this.terminalName,
    this.terminalVersion,
    this.approvedAt,
  });

  /// Authorization number from the card issuer (Shva "מספר אישור").
  final String? approvalNumber;

  /// Voucher (slip) number from the terminal.
  final int? voucherNumber;

  /// Masked card number / last four digits, e.g. `"458000******0000"` or
  /// `"0000"`.
  final String? maskedPan;

  /// Issuing company code: 1 Isracard, 2 Visa CAL, 3 Diners, 4 Amex, 5 JCB,
  /// 6 Leumi Card (Max).
  final String? issuerCode;

  /// Acquiring company code (same code table as [issuerCode]).
  final String? acquirerCode;

  /// Issuer code in the ERP's banks table, when the terminal provides it.
  final int? issuerBankCode;

  /// Card brand / issuer display name.
  final String? brandName;

  /// Credit type: 1 regular, 2 "better"/Isracredit, 6 credit, 8 installments.
  final String? creditType;

  /// Number of installments (1 for a regular charge).
  final int? installments;

  /// First installment amount (installment deals only).
  final double? firstPayment;

  /// Fixed installment amount (installment deals only).
  final double? fixedPayment;

  final String? terminalNumber;
  final String? terminalName;
  final String? terminalVersion;

  /// When the terminal approved the charge.
  final DateTime? approvedAt;

  static const List<String> canonicalKeys = [
    'approval_number',
    'voucher_number',
    'masked_pan',
    'issuer_code',
    'acquirer_code',
    'issuer_bank_code',
    'brand_name',
    'credit_type',
    'installments',
    'first_payment',
    'fixed_payment',
    'terminal_number',
    'terminal_name',
    'terminal_version',
    'approved_at',
  ];

  /// Parses the canonical keys out of a terminal response. Unknown keys are
  /// ignored; every field is optional.
  factory CardApproval.fromTerminalResponse(Map<String, dynamic> json) {
    String? str(String key) {
      final v = json[key];
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    int? integer(String key) {
      final v = json[key];
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v.trim());
      return null;
    }

    double? number(String key) {
      final v = json[key];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v.trim());
      return null;
    }

    final approvedAt = str('approved_at');
    return CardApproval(
      approvalNumber: str('approval_number'),
      voucherNumber: integer('voucher_number'),
      maskedPan: str('masked_pan'),
      issuerCode: str('issuer_code'),
      acquirerCode: str('acquirer_code'),
      issuerBankCode: integer('issuer_bank_code'),
      brandName: str('brand_name'),
      creditType: str('credit_type'),
      installments: integer('installments'),
      firstPayment: number('first_payment'),
      fixedPayment: number('fixed_payment'),
      terminalNumber: str('terminal_number'),
      terminalName: str('terminal_name'),
      terminalVersion: str('terminal_version'),
      approvedAt: approvedAt == null ? null : DateTime.tryParse(approvedAt),
    );
  }
}
