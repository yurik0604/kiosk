import '../../../kiosk/domain/kiosk_payment_config.dart';
import 'synqpay_transport.dart';

/// The `synqpay` vendor's settings, read from the kiosk's effective payment
/// config (the backend's `pos.payment_vendors` schema) with the key paired on
/// this kiosk laid over it.
class SynqpaySettings {
  const SynqpaySettings({
    required this.host,
    this.tls = true,
    this.port,
    this.serialNumber = '',
    this.apiKey = '',
    this.printOnTerminal = false,
    this.currency = ilsCurrency,
  });

  /// ISO 4217 numeric code of the shekel; Synqpay amounts are in agorot.
  static const int ilsCurrency = 376;

  final String host;
  final bool tls;

  /// The configured port: 8443 / 8000 for the terminal's HTTP(S) transport,
  /// 9443 / 9000 for its TCP transport (the driver, whose ports are fixed).
  /// Unset means the TCP default for [tls].
  final int? port;

  /// Printed on the device; needed to pair.
  final String serialNumber;

  /// From pairing; empty until paired.
  final String apiKey;

  /// Print the card slip on the terminal's own printer.
  final bool printOnTerminal;

  /// ISO 4217 numeric currency of every charge.
  final int currency;

  bool get isPaired => apiKey.isNotEmpty;

  SynqpayEndpoint get endpoint =>
      SynqpayEndpoint(host: host, tls: tls, port: port, apiKey: apiKey);

  /// A port the driver won't use (it has fixed ports for TCP and TLS), or null.
  int? get ignoredPort {
    final e = endpoint;
    if (e.isHttp || port == null) return null;
    final fixed = tls
        ? SynqpayEndpoint.tlsDriverPort
        : SynqpayEndpoint.tcpDriverPort;
    return port == fixed ? null : port;
  }

  factory SynqpaySettings.fromConfig(KioskPaymentConfig config) {
    final c = config.config;
    String text(String key) =>
        c[key] is String ? (c[key] as String).trim() : '';
    return SynqpaySettings(
      host: text('host'),
      tls: c['tls'] is bool ? c['tls'] as bool : true,
      port: c['port'] is num ? (c['port'] as num).toInt() : null,
      serialNumber: text('serial_number'),
      apiKey: text('api_key'),
      printOnTerminal: c['print_on_terminal'] == true,
    );
  }

  /// Setting names, with whether the key is set — never its value.
  @override
  String toString() =>
      'SynqpaySettings(${endpoint.describe}, '
      'serial: $serialNumber, paired: $isPaired, '
      'printOnTerminal: $printOnTerminal)';
}
