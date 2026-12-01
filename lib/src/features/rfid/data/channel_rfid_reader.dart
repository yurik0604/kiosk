import 'dart:async';

import 'package:flutter/services.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/cart_activation.dart';
import '../domain/epc_word_rewrite.dart';
import '../domain/reader_config.dart';
import '../domain/reader_event.dart';
import '../domain/reader_status.dart';
import '../domain/tag_write_result.dart';
import 'rfid_reader.dart';

/// Default [RfidReader] implementation backed by the native `kiosk/rfid`
/// MethodChannel + `kiosk/rfid/events` EventChannel.
///
/// All vendor selection happens on the native side: Dart just passes the
/// vendor id in [ReaderConfig] and the native plugin instantiates the matching
/// `VendorDriver`. This keeps Dart 100% vendor-agnostic.
class ChannelRfidReader implements RfidReader {
  ChannelRfidReader({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _method = methodChannel ?? const MethodChannel(_methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(_eventChannelName) {
    _eventSub = _eventChannel
        .receiveBroadcastStream()
        .map<ReaderEvent>(
          (raw) => ReaderEvent.fromMap(raw as Map),
        )
        .listen(_onEvent, onError: _onStreamError);
  }

  static const _methodChannelName = 'kiosk/rfid';
  static const _eventChannelName = 'kiosk/rfid/events';

  final MethodChannel _method;
  final EventChannel _eventChannel;
  late final StreamSubscription<ReaderEvent> _eventSub;

  final StreamController<ReaderEvent> _events = StreamController.broadcast();

  ReaderStatus _status = ReaderStatus.offline;
  String? _vendorId;

  @override
  String get vendorId => _vendorId ?? 'unknown';

  @override
  ReaderStatus get status => _status;

  @override
  Stream<ReaderEvent> get events => _events.stream;

  void _onEvent(ReaderEvent event) {
    if (event is ReaderStatusEvent) {
      _status = event.status;
    } else if (event is ReaderErrorEvent && event.fatal) {
      _status = ReaderStatus.offline;
    }
    _events.add(event);
  }

  void _onStreamError(Object error, StackTrace st) {
    AppLogger.instance.e('RFID event stream error', error: error, stackTrace: st);
    _events.add(ReaderErrorEvent(message: error.toString(), fatal: true));
    _status = ReaderStatus.offline;
  }

  @override
  Future<void> connect(ReaderConfig config) async {
    _vendorId = config.vendor.id;
    try {
      await _method.invokeMethod<void>('connect', config.toChannelMap());
    } on PlatformException catch (e) {
      AppLogger.instance.e('RFID connect failed: ${e.code} ${e.message}');
      rethrow;
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _method.invokeMethod<void>('disconnect');
    } on PlatformException catch (e) {
      AppLogger.instance.w('RFID disconnect: ${e.code} ${e.message}');
    }
  }

  @override
  Future<void> cancelConnect() async {
    try {
      await _method.invokeMethod<void>('cancelConnect');
    } on PlatformException catch (e) {
      AppLogger.instance.w('RFID cancelConnect: ${e.code} ${e.message}');
    }
  }

  @override
  Future<void> startInventory([CartActivation? activation]) async {
    // Only send duty-cycle args when the activation is genuinely active; a
    // disabled/absent activation means "read continuously" and passes nothing,
    // so the native side keeps its historical behavior.
    final args = (activation != null && activation.isActive)
        ? activation.toChannelMap()
        : null;
    await _method.invokeMethod<void>('startInventory', args);
  }

  @override
  Future<void> stopInventory() async {
    await _method.invokeMethod<void>('stopInventory');
  }

  @override
  Future<List<TagWriteResult>> rewriteEpcWords(
    List<EpcWordRewrite> rewrites, {
    required Set<String> expected,
    int wordPointer = 2,
    Duration window = const Duration(seconds: 5),
  }) async {
    if (rewrites.isEmpty) return const [];
    try {
      final raw = await _method.invokeMethod<List<dynamic>>('rewriteEpcWords', {
        'rewrites': [for (final r in rewrites) r.toChannelMap()],
        'expected': expected.toList(),
        'wordPointer': wordPointer,
        'windowMs': window.inMilliseconds,
      });
      if (raw == null) return const [];
      return raw.whereType<Map>().map(TagWriteResult.fromMap).toList();
    } on MissingPluginException {
      throw UnimplementedError('Reader does not support tag writes');
    } on PlatformException catch (e) {
      AppLogger.instance.e('RFID rewriteEpcWords failed: ${e.code} ${e.message}');
      rethrow;
    }
  }

  @override
  Future<List<TagWriteResult>> writeEpcWord(
    List<String> epcs, {
    required String hexWord,
    int wordPointer = 2,
  }) async {
    if (epcs.isEmpty) return const [];
    try {
      final raw = await _method.invokeMethod<List<dynamic>>('writeEpc', {
        'epcs': epcs,
        'hexWord': hexWord,
        'wordPointer': wordPointer,
      });
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => TagWriteResult.fromMap(m))
          .toList();
    } on MissingPluginException {
      // Vendor driver doesn't implement writes at all.
      throw UnimplementedError('Reader does not support tag writes');
    } on PlatformException catch (e) {
      AppLogger.instance.e('RFID writeEpc failed: ${e.code} ${e.message}');
      rethrow;
    }
  }

  @override
  Future<void> dispose() async {
    await _eventSub.cancel();
    await _events.close();
    try {
      await _method.invokeMethod<void>('dispose');
    } on PlatformException catch (_) {
      // Best-effort cleanup; ignore.
    }
  }
}
