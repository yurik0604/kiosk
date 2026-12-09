import 'dart:async';

import 'package:flutter/services.dart';

/// Where and how to reach a Synqpay terminal.
///
/// Synqpay serves one transport, set on the device: HTTP(S) on 8000 / 8443
/// (spoken from Dart, [HttpSynqpayTransport]) or its framed TCP protocol on
/// 9000 / 9443 (the official driver, [MethodChannelSynqpayTransport]). The port
/// says which.
class SynqpayEndpoint {
  const SynqpayEndpoint({
    required this.host,
    this.tls = true,
    int? port,
    this.apiKey = '',
  }) : port = port ?? (tls ? tlsDriverPort : tcpDriverPort);

  static const int httpPort = 8000;
  static const int httpsPort = 8443;
  static const int tcpDriverPort = 9000;
  static const int tlsDriverPort = 9443;

  /// The terminal's IP address or host name on the store network.
  final String host;

  /// Encrypted: HTTPS, or TLS for the driver (Synqpay Root CA either way).
  final bool tls;

  final int port;

  /// The key returned by pairing; empty while pairing (`pair` and
  /// `authenticate` need none).
  final String apiKey;

  /// The terminal serves HTTP(S) on this port (else the driver's TCP).
  bool get isHttp => port == httpPort || port == httpsPort;

  SynqpayEndpoint withApiKey(String key) =>
      SynqpayEndpoint(host: host, tls: tls, port: port, apiKey: key);

  @override
  bool operator ==(Object other) =>
      other is SynqpayEndpoint &&
      other.host == host &&
      other.tls == tls &&
      other.port == port &&
      other.apiKey == apiKey;

  @override
  int get hashCode => Object.hash(host, tls, port, apiKey);

  /// How it's reached, for staff and logs (never the key).
  String get describe =>
      '${isHttp ? (tls ? 'HTTPS' : 'HTTP') : (tls ? 'TLS' : 'TCP')} $host:$port';

  @override
  String toString() =>
      'SynqpayEndpoint($describe, ${apiKey.isEmpty ? 'unpaired' : 'paired'})';
}

/// State of the link to the terminal, as the driver reports it.
enum SynqpayLinkStatus {
  connected,
  disconnected,
  connectError,
  authorizationError;

  static SynqpayLinkStatus fromWire(String? value) => switch (value) {
    'CONNECTED' => connected,
    'CONNECT_ERROR' => connectError,
    'AUTHORIZATION_ERROR' => authorizationError,
    _ => disconnected,
  };
}

/// Something the terminal sent without being asked.
sealed class SynqpayLinkEvent {
  const SynqpayLinkEvent();
}

class SynqpayConnectionEvent extends SynqpayLinkEvent {
  const SynqpayConnectionEvent(this.status);
  final SynqpayLinkStatus status;
}

/// A JSON-RPC notification (e.g. `transactionEvent`), as raw JSON.
class SynqpayNotificationEvent extends SynqpayLinkEvent {
  const SynqpayNotificationEvent(this.json);
  final String json;
}

/// The request never reached the terminal (not connected, driver refused it).
/// Safe to treat as "nothing happened".
class SynqpayNotSentException implements Exception {
  const SynqpayNotSentException(this.message);
  final String message;

  @override
  String toString() => 'Synqpay request not sent: $message';
}

/// The request was sent but no response arrived (connection dropped, timed
/// out). The terminal may have acted on it.
class SynqpayNoResponseException implements Exception {
  const SynqpayNoResponseException(this.message);
  final String message;

  @override
  String toString() => 'No response from the Synqpay terminal: $message';
}

/// Raw pipe to the terminal: JSON-RPC strings in and out. The app uses
/// [RoutingSynqpayTransport] (HTTP(S) from Dart, or the official driver in
/// Kotlin, by port); tests use a fake terminal.
abstract interface class SynqpayTransport {
  /// Points the link at [endpoint] and connects. Idempotent for the same
  /// endpoint (only reconnects a dropped link).
  Future<void> configure(SynqpayEndpoint endpoint);

  Future<bool> isConnected();

  /// Sends one JSON-RPC request; completes with the response JSON. Throws
  /// [SynqpayNotSentException] or [SynqpayNoResponseException].
  Future<String> send(String json);

  /// Connection changes and notifications.
  Stream<SynqpayLinkEvent> get events;

  Future<void> close();
}

/// [SynqpayTransport] over the Synqpay Driver (`SynqpayPlugin.kt`): the
/// terminal's TCP transport, ports 9000 / 9443 (fixed by the driver).
class MethodChannelSynqpayTransport implements SynqpayTransport {
  MethodChannelSynqpayTransport({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _method = methodChannel ?? const MethodChannel('kiosk/synqpay'),
       _events = eventChannel ?? const EventChannel('kiosk/synqpay/events');

  final MethodChannel _method;
  final EventChannel _events;

  late final Stream<SynqpayLinkEvent> _stream = _events
      .receiveBroadcastStream()
      .map(_parseEvent)
      .where((e) => e != null)
      .cast<SynqpayLinkEvent>()
      .asBroadcastStream();

  @override
  Stream<SynqpayLinkEvent> get events => _stream;

  static SynqpayLinkEvent? _parseEvent(Object? raw) {
    if (raw is! Map) return null;
    return switch (raw['type']) {
      'connection' => SynqpayConnectionEvent(
        SynqpayLinkStatus.fromWire(raw['status'] as String?),
      ),
      'notification' when raw['json'] is String => SynqpayNotificationEvent(
        raw['json'] as String,
      ),
      _ => null,
    };
  }

  @override
  Future<void> configure(SynqpayEndpoint endpoint) =>
      _method.invokeMethod<void>('configure', {
        'host': endpoint.host,
        'tls': endpoint.tls,
        'apiKey': endpoint.apiKey,
      });

  @override
  Future<bool> isConnected() async =>
      await _method.invokeMethod<bool>('isConnected') ?? false;

  @override
  Future<String> send(String json) async {
    try {
      final response = await _method.invokeMethod<String>('request', {
        'json': json,
      });
      if (response == null) {
        throw const SynqpayNoResponseException('empty response');
      }
      return response;
    } on PlatformException catch (e) {
      if (e.code == 'CONNECTION_LOST') {
        throw SynqpayNoResponseException(e.message ?? e.code);
      }
      // NOT_SENT, BAD_ARGS, FAILED: refused before it reached the terminal.
      throw SynqpayNotSentException(e.message ?? e.code);
    } on MissingPluginException {
      throw const SynqpayNotSentException(
        'the Synqpay driver is not available on this platform',
      );
    }
  }

  @override
  Future<void> close() => _method.invokeMethod<void>('close');
}
