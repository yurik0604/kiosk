import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/logging/app_logger.dart';
import '../domain/detacher.dart';
import '../domain/detacher_config.dart';
import '../domain/detacher_vendor.dart';

/// [Detacher] for the Sensormatic IDKM-1000, driven through the Sensormatic POS
/// app (`sensormaticPOS`, "POS API Specification V0.99") that runs on the
/// paired IDX-4000 reader and serves a JSON REST API on port 8089.
///
/// Uses the spec's Hybrid flow, where another system made the sale:
/// `POST /transaction` (mode `DetachingOnly`) → `POST /transaction/detach-list`
/// (the paid EPCs) → poll `GET /transaction` → `DELETE /transaction`. For each
/// listed tag the shopper presents, the reader writes the tag's sold mark and
/// then fires the detacher. Tags outside the reader's hard-tag mask report
/// `Unknown` and are never released.
///
/// The POS app is itself the reader's LLRP client and the reader accepts only
/// one, so the kiosk must release its own reader connection for the whole
/// session ([needsReaderHandover]). A start while the kiosk still holds the
/// reader fails with `checkConnectionStatus() failed, rc=-5`; it is retried a
/// few times because the kiosk's disconnect completes asynchronously.
///
/// The sold mark is the window of EPC bits the reader sets to 1 before firing
/// the detacher (`SoldBits` at `SoldBitsPointer`; it cannot write a chosen
/// value — e.g. 16 bits at 0 turns `3036…` into `FFFF…`). [soldMark] is applied before each session, and only when the reader
/// differs: the reader keeps API changes only until its POS app restarts.
class SensormaticPosDetacher implements Detacher {
  SensormaticPosDetacher({
    required String host,
    int port = defaultPort,
    required String posId,
    this.soldMark = DetacherSoldMark.firstWord,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 40),
    this.abandonTimeout = const Duration(seconds: 4),
    this.busyRetryDelay = const Duration(seconds: 2),
    this.busyRetries = 4,
  }) : _base = Uri(scheme: 'http', host: host, port: port),
       _posId = posId,
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// The POS app's default HTTP port.
  static const defaultPort = 8089;

  /// How released tags are marked sold.
  final DetacherSoldMark soldMark;

  /// Per-request limit. Generous: the first session start after a reader
  /// reboot (or after a busy start) takes ~25 s; a normal start takes ~3 s.
  final Duration requestTimeout;

  /// Limit for [abandon], which runs on the startup path.
  final Duration abandonTimeout;

  /// Wait between start attempts while the reader is still held by the kiosk.
  final Duration busyRetryDelay;

  /// Extra start attempts while the reader is still held by the kiosk.
  final int busyRetries;

  final Uri _base;
  final String _posId;
  final http.Client _client;
  final bool _ownsClient;

  /// The EPCs of the open session, in the order they were sent.
  List<String> _sent = const [];

  /// The last state read from the detacher, returned by [close] when the
  /// session is already gone.
  DetachSnapshot _last = const DetachSnapshot();

  @override
  DetacherVendor get vendor => DetacherVendor.sensormaticIdkm1000;

  @override
  bool get needsReaderHandover => true;

  /// The reader's detacher dwell time (`TagDetachingDwellTimeMS`, read before
  /// each session) plus [_settleMargin]; the shipped 3.5 s dwell until read.
  @override
  Duration get settleAfterRelease => _settleAfterRelease;
  Duration _settleAfterRelease =
      const Duration(milliseconds: 3500) + _settleMargin;

  /// Extra time after the dwell for the detacher to re-lock.
  static const _settleMargin = Duration(milliseconds: 1500);

  @override
  Future<DetachSnapshot> open({
    required String reference,
    required List<String> epcs,
  }) async {
    _sent = List.unmodifiable(epcs);
    _last = DetachSnapshot(
      items: [
        for (final epc in epcs)
          DetachItem(epc: epc, status: DetachItemStatus.waiting),
      ],
    );
    await _prepareReaderConfig();
    await _startTransaction(reference);
    await _send('POST', '/transaction/detach-list', body: {'Products': epcs});
    return poll();
  }

  /// `(SoldBits, SoldBitsPointer)` for each sold mark. The filter bit is the
  /// spec's example (bit 10, the last SGTIN filter bit); the first word is the
  /// app's shipped default.
  static (int, int) _soldWindow(DetacherSoldMark mark) => switch (mark) {
    DetacherSoldMark.firstWord => (16, 0),
    DetacherSoldMark.filterBit => (1, 10),
  };

  /// Read the reader's POS config: take its detacher dwell time for
  /// [settleAfterRelease], and make its sold mark match [soldMark].
  ///
  /// The reader takes only a complete config, so the current one is sent back
  /// with the new window. A write must carry the tag access passwords, which
  /// the reader never returns; they are sent as the default (none) — so this
  /// writes only when the mark actually differs.
  Future<void> _prepareReaderConfig() async {
    final (bits, pointer) = _soldWindow(soldMark);
    final current = await _send('GET', '/posconfig');
    if (current is! Map<String, dynamic>) {
      throw const DetacherException('GET /posconfig returned no config');
    }
    final dwell = current['TagDetachingDwellTimeMS'];
    if (dwell is num && dwell > 0) {
      _settleAfterRelease =
          Duration(milliseconds: dwell.toInt()) + _settleMargin;
    }
    if (current['SoldBits'] == bits && current['SoldBitsPointer'] == pointer) {
      return;
    }
    AppLogger.instance.i(
      'Detacher: setting the sold mark to $bits bit(s) at $pointer '
      '(was ${current['SoldBits']} at ${current['SoldBitsPointer']})',
    );
    await _send(
      'POST',
      '/posconfig',
      body: {
        ...current,
        'SoldBits': bits,
        'SoldBitsPointer': pointer,
        'PasswordKeyPointer': 0,
        'PasswordKeyBits': 0,
        'password': <String, String>{},
      },
    );
  }

  Future<void> _startTransaction(String reference) async {
    for (var attempt = 0; ; attempt++) {
      try {
        await _send(
          'POST',
          '/transaction',
          body: {'Id': reference, 'PosId': _posId, 'Mode': 'DetachingOnly'},
        );
        return;
      } on DetacherException catch (e) {
        if (!e.readerBusy || attempt >= busyRetries) rethrow;
        AppLogger.instance.w(
          'Detacher: reader still held, retrying start '
          '(${attempt + 1}/$busyRetries)',
        );
        await Future<void>.delayed(busyRetryDelay);
      }
    }
  }

  @override
  Future<DetachSnapshot> poll() async {
    try {
      return _snapshot(await _send('GET', '/transaction'));
    } on _NoActiveTransaction {
      throw const DetacherException('The detach session is no longer open');
    }
  }

  @override
  Future<DetachSnapshot> close() async {
    try {
      return _snapshot(await _send('DELETE', '/transaction'));
    } on _NoActiveTransaction {
      // Already ended (e.g. by an earlier close) — nothing left to release.
      return _last;
    }
  }

  @override
  Future<void> abandon() async {
    try {
      await _send('DELETE', '/transaction', timeout: abandonTimeout);
      AppLogger.instance.w('Detacher: ended a session left open');
    } on _NoActiveTransaction {
      // The normal case: nothing was left open.
    } on DetacherException catch (e) {
      AppLogger.instance.w('Detacher: could not end a stale session: $e');
    }
  }

  /// The POS app resets the detacher in its first session after it starts
  /// (`ResetDetacherOnce`, ~20 s); later sessions start in ~3 s. An empty
  /// session takes that reset now, and the reader's sold mark is set now too,
  /// so the first sale only reads the config back.
  @override
  Future<DetacherWarmUp> warmUp() async {
    final watch = Stopwatch()..start();
    try {
      await _prepareReaderConfig();
      await _startTransaction('kiosk-warm-up');
      await _send('DELETE', '/transaction');
      AppLogger.instance.i(
        'Detacher: warmed up in ${watch.elapsed.inMilliseconds} ms',
      );
      return DetacherWarmUp.ready;
    } on DetacherException catch (e) {
      if (e.unreachable) return DetacherWarmUp.unreachable;
      AppLogger.instance.w('Detacher: warm-up failed: $e');
      await abandon();
      return DetacherWarmUp.failed;
    }
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
  }

  /// Send one API request. Returns the decoded JSON body (null for 204/empty).
  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) async {
    final limit = timeout ?? requestTimeout;
    final request = http.Request(method, _base.replace(path: path))
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(limit);
      response = await http.Response.fromStream(streamed).timeout(limit);
    } on TimeoutException {
      throw DetacherException('$method $path timed out', unreachable: true);
    } on http.ClientException catch (e) {
      throw DetacherException(
        '$method $path failed: ${e.message}',
        unreachable: true,
      );
    }

    final status = response.statusCode;
    if (status == 200 || status == 204) {
      if (response.body.trim().isEmpty) return null;
      try {
        return jsonDecode(response.body);
      } on FormatException {
        throw DetacherException('$method $path returned malformed JSON');
      }
    }

    final message = _errorMessage(response.body) ?? 'HTTP $status';
    if (message.contains('Active transaction not found')) {
      throw _NoActiveTransaction(message);
    }
    throw DetacherException(
      '$method $path: $message',
      readerBusy:
          message.contains('checkConnectionStatus') ||
          message.contains('rc=-5'),
    );
  }

  /// The detail of an error response. The POS app prefixes the JSON with a
  /// status line (`Error 400: Bad Request`), and reports either
  /// `RunTimeError` (string) or `RunTimeErrors` / `InitErrors` (lists).
  static String? _errorMessage(String body) {
    final start = body.indexOf('{');
    if (start < 0) return body.trim().isEmpty ? null : body.trim();
    try {
      final json = jsonDecode(body.substring(start));
      if (json is! Map) return null;
      for (final key in const ['RunTimeError', 'RunTimeErrors', 'InitErrors']) {
        final value = json[key];
        if (value is String) return value;
        if (value is List) return value.join('; ');
      }
    } on FormatException {
      return body.trim();
    }
    return null;
  }

  DetachSnapshot _snapshot(Object? json) {
    final map = json is Map ? json : const {};
    final reported = <String, DetachItem>{};
    final products = map['Products'];
    if (products is List) {
      for (final p in products.whereType<Map>()) {
        final epc = (p['Epc'] as String? ?? '').toLowerCase();
        if (epc.isEmpty) continue;
        reported[epc] = DetachItem(
          epc: epc,
          status: _status(p['Status'] as String?),
          retries: _int(p['Retries']),
        );
      }
    }
    final passbys = map['Passbys'];
    _last = DetachSnapshot(
      items: [for (final epc in _sent) _itemFor(epc, reported)],
      unexpected: passbys is List
          ? passbys.whereType<String>().toList()
          : const [],
    );
    return _last;
  }

  /// [epc] as sent (original casing) with the status the detacher reported for
  /// it; `waiting` when it is not reported yet.
  static DetachItem _itemFor(String epc, Map<String, DetachItem> reported) {
    final hit = reported[epc.toLowerCase()];
    return DetachItem(
      epc: epc,
      status: hit?.status ?? DetachItemStatus.waiting,
      retries: hit?.retries ?? 0,
    );
  }

  static DetachItemStatus _status(String? status) => switch (status) {
    'Detached' => DetachItemStatus.detached,
    'Detached-Flip-Error' => DetachItemStatus.detachedUnmarked,
    'Detached-Error' => DetachItemStatus.failed,
    'Unknown' => DetachItemStatus.notDetachable,
    // 'Detachable', and anything a newer app version adds.
    _ => DetachItemStatus.waiting,
  };

  /// The spec shows `Retries` as a string ("0") and the app sends a number.
  static int _int(Object? value) => switch (value) {
    num() => value.toInt(),
    String() => int.tryParse(value) ?? 0,
    _ => 0,
  };
}

/// The POS app has no open transaction.
class _NoActiveTransaction extends DetacherException {
  const _NoActiveTransaction(super.message);
}
