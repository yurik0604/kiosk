import '../../printer/domain/printer_config.dart';
import '../../printer/domain/printer_vendor.dart';
import '../../printer/domain/receipt_language.dart';

/// Receipt-printer configuration carried on a [Kiosk] (`printer_config`).
///
/// Mirrors the backend `printer_config` JSON. The kiosk's receipt printer is a
/// LAN-attached ESC/POS thermal printer (e.g. the SNBC BTP-S80), reached over a
/// raw TCP socket. `port` defaults to 9100 — the standard RAW/JetDirect printing
/// port these printers listen on.
class KioskPrinterConfig {
  const KioskPrinterConfig({
    this.vendor = '',
    this.ip = '',
    this.port = defaultPort,
    this.enabled = true,
    this.language = ReceiptLanguage.english,
  });

  /// Standard RAW/JetDirect TCP port for network ESC/POS printers.
  static const int defaultPort = 9100;

  /// Printer vendor/model label, e.g. `SNBC BTP-S80`. Empty → generic ESC/POS.
  final String vendor;

  /// Printer host/IP on the LAN. Empty when unconfigured.
  final String ip;

  /// Printer TCP port (RAW printing standard is 9100).
  final int port;

  /// Whether printing is enabled for this kiosk. When false, the app falls back
  /// to the simulated delivery service (no real hardware I/O).
  final bool enabled;

  /// The language receipts print in (`language`: `en` | `he`). A backend
  /// that predates the setting sends none: English.
  final ReceiptLanguage language;

  /// A real printer is usable only when enabled and given a host.
  bool get isConfigured => enabled && ip.isNotEmpty;

  factory KioskPrinterConfig.fromJson(Map<String, dynamic> json) {
    return KioskPrinterConfig(
      vendor: json['vendor'] as String? ?? '',
      ip: json['ip'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? defaultPort,
      enabled: json['enabled'] as bool? ?? true,
      language: ReceiptLanguage.fromCode(json['language'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
    'vendor': vendor,
    'ip': ip,
    'port': port,
    'enabled': enabled,
    'language': language.code,
  };

  /// Map this server config onto the app's runtime [PrinterConfig] (the shape
  /// the factory + transport consume).
  ///
  /// - [vendor] (label, e.g. `"SNBC BTP-S80"`) → [PrinterVendor] by display
  ///   name, defaulting to generic ESC/POS when unknown/empty.
  /// - [ip] → `host`, [port] → `port` (9100 when absent).
  PrinterConfig toPrinterConfig() {
    final resolvedVendor =
        PrinterVendor.fromDisplayName(vendor) ?? PrinterVendor.escPosGeneric;
    return PrinterConfig(
      vendor: resolvedVendor,
      host: ip,
      port: port,
      language: language,
    );
  }

  KioskPrinterConfig copyWith({
    String? vendor,
    String? ip,
    int? port,
    bool? enabled,
    ReceiptLanguage? language,
  }) {
    return KioskPrinterConfig(
      vendor: vendor ?? this.vendor,
      ip: ip ?? this.ip,
      port: port ?? this.port,
      enabled: enabled ?? this.enabled,
      language: language ?? this.language,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KioskPrinterConfig &&
      other.vendor == vendor &&
      other.ip == ip &&
      other.port == port &&
      other.enabled == enabled &&
      other.language == language;

  @override
  int get hashCode => Object.hash(vendor, ip, port, enabled, language);
}
