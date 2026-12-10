import 'printer_vendor.dart';
import 'receipt_language.dart';

/// Runtime receipt-printer configuration — the shape the factory and transport
/// consume. Built from the backend `printer_config` via
/// `KioskPrinterConfig.toPrinterConfig()`.
class PrinterConfig {
  const PrinterConfig({
    required this.vendor,
    required this.host,
    this.port = 9100,
    this.connectTimeout = const Duration(seconds: 5),
    this.language = ReceiptLanguage.english,
  });

  /// Which handler/profile drives this printer.
  final PrinterVendor vendor;

  /// Printer host/IP on the LAN.
  final String host;

  /// TCP port (RAW/JetDirect standard is 9100).
  final int port;

  /// How long to wait for the TCP connection before failing the print.
  final Duration connectTimeout;

  /// The language receipts print in.
  final ReceiptLanguage language;

  bool get isConfigured => host.isNotEmpty;

  PrinterConfig copyWith({
    PrinterVendor? vendor,
    String? host,
    int? port,
    Duration? connectTimeout,
    ReceiptLanguage? language,
  }) {
    return PrinterConfig(
      vendor: vendor ?? this.vendor,
      host: host ?? this.host,
      port: port ?? this.port,
      connectTimeout: connectTimeout ?? this.connectTimeout,
      language: language ?? this.language,
    );
  }
}
