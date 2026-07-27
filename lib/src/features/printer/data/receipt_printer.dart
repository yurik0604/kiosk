import '../domain/printer_hardware_status.dart';
import '../domain/receipt_document.dart';

/// Thrown when a receipt can't be printed (unreachable printer, connect
/// timeout, socket error). Carries a human-readable [message] the checkout error
/// stage surfaces to the shopper.
class ReceiptPrintException implements Exception {
  const ReceiptPrintException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() =>
      'ReceiptPrintException: $message${cause != null ? ' ($cause)' : ''}';
}

/// A concrete receipt printer transport. Implementations own the wire protocol
/// (ESC/POS over TCP today; StarPRNT/ZPL could be added behind the same seam).
///
/// Built per-config by `ReceiptPrinterFactory`; one instance may serve many
/// jobs. Implementations must not hold a socket open between [printReceipt]
/// calls — each call connects, writes, and disconnects.
abstract class ReceiptPrinter {
  /// Renders and prints [document], throwing [ReceiptPrintException] on any
  /// failure. Completes when the bytes have been flushed to the printer.
  Future<void> printReceipt(ReceiptDocument document);

  /// Queries the printer's real-time hardware state (paper, cover, error).
  ///
  /// Returns [PrinterHardwareStatus.noReply] when the printer can't be reached
  /// or doesn't answer within its timeout — callers treat that as "unknown" and
  /// fall back to fire-and-forget. Implementations that can't query status at
  /// all return a no-reply status rather than throwing.
  Future<PrinterHardwareStatus> queryStatus();
}
