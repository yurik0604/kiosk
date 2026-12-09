import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'synqpay_transport.dart';

/// Synqpay's HTTP(S) transport (docs.synqpay.com/api/transport/http): one
/// `POST /synqpay` per JSON-RPC request, the pairing key in the `api-key`
/// header, HTTPS verified against the Synqpay Root CA (the terminal's
/// certificate names its IP address). HTTP has no notifications, so a sale
/// shows no card/PIN progress — only its outcome.
///
/// What reached the terminal is told apart carefully: failing to open the
/// connection (or a 401 / 404, which the terminal answers without processing)
/// is [SynqpayNotSentException]; any failure after the request went out is
/// [SynqpayNoResponseException] (the terminal may have acted on it).
class HttpSynqpayTransport implements SynqpayTransport {
  HttpSynqpayTransport({Future<List<int>> Function()? rootCa})
    : _rootCa = rootCa ?? _bundledRootCa;

  /// The Synqpay Root CA shipped with the app.
  static const rootCaAsset = 'assets/certs/synqpay_root_ca.pem';

  static Future<List<int>> _bundledRootCa() async =>
      (await rootBundle.load(rootCaAsset)).buffer.asUint8List();

  /// How long opening a connection may take.
  static const Duration connectTimeout = Duration(seconds: 8);

  final Future<List<int>> Function() _rootCa;
  final _events = StreamController<SynqpayLinkEvent>.broadcast();

  SynqpayEndpoint? _endpoint;
  HttpClient? _client;

  @override
  Stream<SynqpayLinkEvent> get events => _events.stream;

  @override
  Future<void> configure(SynqpayEndpoint endpoint) async {
    if (endpoint == _endpoint && _client != null) return;
    _client?.close(force: true);
    final context = endpoint.tls
        ? (SecurityContext(withTrustedRoots: false)
            ..setTrustedCertificatesBytes(await _rootCa()))
        : null;
    _client = HttpClient(context: context)
      ..connectionTimeout = connectTimeout
      ..idleTimeout = const Duration(seconds: 30);
    _endpoint = endpoint;
    // Stateless: every request opens (or reuses) its own connection.
    _events.add(const SynqpayConnectionEvent(SynqpayLinkStatus.connected));
  }

  @override
  Future<bool> isConnected() async => _client != null;

  @override
  Future<String> send(String json) async {
    final client = _client;
    final endpoint = _endpoint;
    if (client == null || endpoint == null) {
      throw const SynqpayNotSentException('not configured');
    }
    final uri = Uri(
      scheme: endpoint.tls ? 'https' : 'http',
      host: endpoint.host,
      port: endpoint.port,
      path: '/synqpay',
    );

    final HttpClientRequest request;
    try {
      request = await client.postUrl(uri);
    } on Exception catch (e) {
      // Connection refused, TLS handshake failed, timeout: nothing went out.
      throw SynqpayNotSentException('cannot reach ${endpoint.describe}: $e');
    }
    request.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    if (endpoint.apiKey.isNotEmpty) {
      request.headers.set('api-key', endpoint.apiKey);
    }
    final body = utf8.encode(json);
    // A fixed length, not chunked: the terminal's server doesn't read chunked
    // bodies (it answers Parse Error).
    request.contentLength = body.length;
    request.add(body);

    final HttpClientResponse response;
    final String reply;
    try {
      response = await request.close();
      reply = await utf8.decodeStream(response);
    } on Exception catch (e) {
      throw SynqpayNoResponseException('$e');
    }
    switch (response.statusCode) {
      case HttpStatus.ok:
        return reply;
      case HttpStatus.unauthorized:
        _events.add(
          const SynqpayConnectionEvent(SynqpayLinkStatus.authorizationError),
        );
        throw const SynqpayNotSentException(
          'the terminal refused the API key (401) — pair the kiosk again',
        );
      case HttpStatus.notFound:
        throw SynqpayNotSentException('no Synqpay service at $uri (404)');
      default:
        throw SynqpayNoResponseException('HTTP ${response.statusCode}');
    }
  }

  @override
  Future<void> close() async {
    _client?.close(force: true);
    _client = null;
    _endpoint = null;
    _events.add(const SynqpayConnectionEvent(SynqpayLinkStatus.disconnected));
  }
}

/// Picks the transport the terminal serves, by the endpoint's port: HTTP(S)
/// on 8000 / 8443, the official driver (TCP / TLS) otherwise.
class RoutingSynqpayTransport implements SynqpayTransport {
  RoutingSynqpayTransport({SynqpayTransport? http, SynqpayTransport? driver})
    : _http = http ?? HttpSynqpayTransport(),
      _driver = driver ?? MethodChannelSynqpayTransport();

  final SynqpayTransport _http;
  final SynqpayTransport _driver;
  SynqpayTransport? _active;

  /// Events of the active transport only. Subscribed on first configure, so
  /// the driver's channel isn't opened until a terminal is set up.
  final _events = StreamController<SynqpayLinkEvent>.broadcast();
  bool _subscribed = false;

  void _subscribe() {
    if (_subscribed) return;
    _subscribed = true;
    for (final transport in [_http, _driver]) {
      transport.events.listen((event) {
        if (identical(transport, _active)) _events.add(event);
      });
    }
  }

  @override
  Stream<SynqpayLinkEvent> get events => _events.stream;

  SynqpayTransport get _current =>
      _active ??
      (throw const SynqpayNotSentException('the terminal is not configured'));

  @override
  Future<void> configure(SynqpayEndpoint endpoint) async {
    _subscribe();
    final next = endpoint.isHttp ? _http : _driver;
    if (_active != null && !identical(_active, next)) await _active!.close();
    _active = next;
    await next.configure(endpoint);
  }

  @override
  Future<bool> isConnected() async => await _active?.isConnected() ?? false;

  @override
  Future<String> send(String json) async => _current.send(json);

  @override
  Future<void> close() async {
    await _active?.close();
    _active = null;
  }
}
