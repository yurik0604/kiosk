import '../domain/printer_config.dart';
import '../domain/printer_vendor.dart';
import 'esc_pos_network_printer.dart';
import 'receipt_printer.dart';

/// Builds the right [ReceiptPrinter] for a given [PrinterConfig].
///
/// Today every supported vendor speaks ESC/POS over TCP, so they all route to
/// [EscPosNetworkPrinter] (parameterized by the vendor's paper size / profile /
/// cut mode). A model that speaks a genuinely different protocol — Star's native
/// StarPRNT, ZPL label printers — gets a new transport class and a branch here,
/// leaving the checkout flow untouched. Mirrors `RfidReaderRegistry`.
class ReceiptPrinterFactory {
  const ReceiptPrinterFactory();

  ReceiptPrinter create(PrinterConfig config) {
    switch (config.vendor) {
      case PrinterVendor.escPosGeneric:
      case PrinterVendor.snbcBtpS80:
        return EscPosNetworkPrinter(config);
    }
  }
}
