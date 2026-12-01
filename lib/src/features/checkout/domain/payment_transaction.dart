enum PaymentTransactionStatus {
  idle,
  waitingForCard,
  processing,
  approved,

  /// The card was approved and the sale is being recorded in the ERP (to get
  /// the official invoice number onto the receipt). Only on kiosks with an ERP.
  registeringSale,

  /// Payment succeeded; the shopper is choosing their receipt options
  /// (exchange slip? print or SMS?).
  choosingReceipt,
  declined,

  /// A print job is running (the receipt, and optionally an exchange slip).
  printingReceipt,

  /// An SMS with the receipt (and optional exchange slip) is being sent.
  sendingSms,

  /// The receipt couldn't be printed / sent (or took too long). The sale itself
  /// is done: the shopper can try again, switch to the other delivery, or go
  /// on without a receipt.
  receiptFailed,
  completed,
  error,
}

class PaymentTransaction {
  const PaymentTransaction({
    this.status = PaymentTransactionStatus.idle,
    this.transactionId,
    this.amount = 0,
    this.message,
    this.terminalResponse,
    this.invoiceNumber,
  });

  final PaymentTransactionStatus status;
  final String? transactionId;
  final double amount;
  final String? message;

  /// The terminal SDK's response for the approved charge (normalized to the
  /// `CardApproval` canonical keys by the terminal adapter). Stored verbatim on
  /// the transaction record.
  final Map<String, dynamic>? terminalResponse;

  /// The ERP document (invoice) number, once the sale is recorded in the ERP.
  final String? invoiceNumber;

  bool get isTerminalStage =>
      status == PaymentTransactionStatus.waitingForCard ||
      status == PaymentTransactionStatus.processing;

  bool get isApproved => status == PaymentTransactionStatus.approved;

  bool get isRegisteringSale =>
      status == PaymentTransactionStatus.registeringSale;

  /// The shopper is picking receipt options after a successful payment.
  bool get isChoosingReceipt =>
      status == PaymentTransactionStatus.choosingReceipt;

  /// A delivery (print or SMS) is in progress.
  bool get isDelivering =>
      status == PaymentTransactionStatus.printingReceipt ||
      status == PaymentTransactionStatus.sendingSms;

  /// Printing / sending the receipt failed; awaiting the shopper's choice.
  bool get isReceiptFailed => status == PaymentTransactionStatus.receiptFailed;

  bool get isCompleted => status == PaymentTransactionStatus.completed;

  bool get isFailed =>
      status == PaymentTransactionStatus.declined ||
      status == PaymentTransactionStatus.error;

  PaymentTransaction copyWith({
    PaymentTransactionStatus? status,
    String? transactionId,
    double? amount,
    String? message,
    Map<String, dynamic>? terminalResponse,
    String? invoiceNumber,
  }) => PaymentTransaction(
    status: status ?? this.status,
    transactionId: transactionId ?? this.transactionId,
    amount: amount ?? this.amount,
    message: message ?? this.message,
    terminalResponse: terminalResponse ?? this.terminalResponse,
    invoiceNumber: invoiceNumber ?? this.invoiceNumber,
  );
}
