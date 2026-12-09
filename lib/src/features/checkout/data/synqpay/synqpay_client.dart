import 'dart:async';
import 'dart:convert';

import '../../../../core/logging/app_logger.dart';
import 'synqpay_transport.dart';

final _log = AppLogger.instance;

/// Synqpay application error codes (docs.synqpay.com/api/errors).
abstract final class SynqpayErrorCode {
  static const general = 100;
  static const illegalRequest = 101;
  static const missingParam = 102;
  static const invalidParam = 103;
  static const illegalState = 201;
  static const screenNotReady = 202;
  static const insufficientBattery = 203;
  static const paymentMethodDisabled = 300;
  static const hostNotReady = 301;
  static const transactionNotFound = 302;
  static const transactionAlreadyExist = 303;
  static const illegalTransactionStatus = 304;
}

/// The terminal received the request and refused it (a JSON-RPC `error`).
/// Nothing was processed.
class SynqpayRpcException implements Exception {
  const SynqpayRpcException(this.code, this.message, [this.data]);

  final int code;
  final String message;
  final Object? data;

  @override
  String toString() =>
      'Synqpay error $code: $message${data == null ? '' : ' ($data)'}';
}

/// The terminal couldn't be reached at all (no connection, refused pairing
/// key). Nothing was sent.
class SynqpayUnreachableException extends SynqpayNotSentException {
  const SynqpayUnreachableException(super.message);
}

/// JSON-RPC 2.0 over a [SynqpayTransport]: one connection to one terminal.
///
/// Requests go out one at a time — the terminal works on one command at a time
/// (state `IDLE` → `TRANSACTION` …), except [cancel]-style calls the caller
/// sends with `exclusive: false` while a transaction is in progress.
class SynqpayClient {
  SynqpayClient(this._transport);

  final SynqpayTransport _transport;

  SynqpayEndpoint? _endpoint;
  SynqpayLinkStatus _status = SynqpayLinkStatus.disconnected;
  int _nextId = 0;
  Future<void> _queue = Future<void>.value();

  StreamSubscription<SynqpayLinkEvent>? _eventsSub;
  final _statusChanges = StreamController<SynqpayLinkStatus>.broadcast();
  final _notifications =
      StreamController<
        ({String method, Map<String, dynamic> params})
      >.broadcast();

  /// How long [connect] waits for the link to come up.
  static const Duration connectTimeout = Duration(seconds: 8);

  /// Default wait for a response. Long-running commands pass their own.
  static const Duration requestTimeout = Duration(seconds: 20);

  SynqpayLinkStatus get status => _status;

  Stream<SynqpayLinkStatus> get statusChanges => _statusChanges.stream;

  /// JSON-RPC notifications (`transactionEvent` …).
  Stream<({String method, Map<String, dynamic> params})> get notifications =>
      _notifications.stream;

  void _listen() {
    _eventsSub ??= _transport.events.listen((event) {
      switch (event) {
        case SynqpayConnectionEvent(:final status):
          if (status != _status) _log.i('Synqpay link: ${status.name}');
          _status = status;
          _statusChanges.add(status);
        case SynqpayNotificationEvent(:final json):
          final decoded = _decode(json);
          final method = decoded?['method'];
          if (method is String) {
            final params = decoded?['params'];
            _notifications.add((
              method: method,
              params: params is Map<String, dynamic> ? params : const {},
            ));
          }
      }
    });
  }

  /// Points the client at [endpoint] and waits until the link is up. Throws
  /// [SynqpayUnreachableException] when it doesn't come up in time.
  Future<void> connect(SynqpayEndpoint endpoint) async {
    _listen();
    final changed = endpoint != _endpoint;
    if (changed) _status = SynqpayLinkStatus.disconnected;
    _endpoint = endpoint;
    // Listen before configuring: the driver may report the outcome at once.
    final reported = statusChanges
        .firstWhere((s) => s != SynqpayLinkStatus.disconnected)
        .timeout(
          connectTimeout,
          onTimeout: () => SynqpayLinkStatus.disconnected,
        );
    try {
      await _transport.configure(endpoint);
    } on Exception catch (e) {
      unawaited(reported.then((_) {}, onError: (_) {}));
      throw SynqpayUnreachableException('$e');
    }
    if (await _transport.isConnected()) {
      unawaited(reported.then((_) {}, onError: (_) {}));
      _status = SynqpayLinkStatus.connected;
      return;
    }
    final outcome = await reported;
    switch (outcome) {
      case SynqpayLinkStatus.connected:
        return;
      case SynqpayLinkStatus.authorizationError:
        throw const SynqpayUnreachableException(
          'the terminal refused the API key — pair the kiosk again',
        );
      case SynqpayLinkStatus.connectError:
      case SynqpayLinkStatus.disconnected:
        // The driver may connect without reporting it; trust the live state.
        if (await _transport.isConnected()) {
          _status = SynqpayLinkStatus.connected;
          return;
        }
        throw SynqpayUnreachableException(
          'no connection to ${endpoint.describe}',
        );
    }
  }

  /// Calls [method] and returns its `result` (null when the method returns
  /// none). Throws [SynqpayRpcException] when the terminal refused it,
  /// [SynqpayNotSentException] when it never went out, and
  /// [SynqpayNoResponseException] when it went out but no answer came back.
  ///
  /// [exclusive] calls wait for the previous one to finish; non-exclusive ones
  /// (`cancel`, `getStatus`) go out at once.
  Future<Map<String, dynamic>?> call(
    String method, {
    Map<String, dynamic>? params,
    Duration timeout = requestTimeout,
    bool exclusive = true,
  }) {
    if (!exclusive) return _send(method, params, timeout);
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    return previous
        .then((_) => _send(method, params, timeout))
        .whenComplete(done.complete);
  }

  Future<Map<String, dynamic>?> _send(
    String method,
    Map<String, dynamic>? params,
    Duration timeout,
  ) async {
    final id = 'k${DateTime.now().millisecondsSinceEpoch}-${_nextId++}';
    final request = jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    });
    final raw = await _transport
        .send(request)
        .timeout(
          timeout,
          onTimeout: () => throw SynqpayNoResponseException(
            '$method: no answer within ${timeout.inSeconds} s',
          ),
        );
    final response = _decode(raw);
    if (response == null) {
      throw SynqpayNoResponseException('$method: unreadable response');
    }
    final error = response['error'];
    if (error is Map) {
      throw SynqpayRpcException(
        (error['code'] as num?)?.toInt() ?? SynqpayErrorCode.general,
        '${error['message'] ?? 'error'}',
        error['data'],
      );
    }
    final result = response['result'];
    return result is Map<String, dynamic> ? result : null;
  }

  static Map<String, dynamic>? _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> close() async {
    await _eventsSub?.cancel();
    _eventsSub = null;
    _endpoint = null;
    _status = SynqpayLinkStatus.disconnected;
    await _transport.close();
  }
}
