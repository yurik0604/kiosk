import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/cart_activation.dart';
import '../domain/epc_word_rewrite.dart';
import '../domain/reader_config.dart';
import '../domain/reader_event.dart';
import '../domain/reader_status.dart';
import '../domain/tag_write_result.dart';
import 'rfid_reader.dart';
import 'rfid_reader_registry.dart';

class RfidReaderState {
  const RfidReaderState({
    required this.status,
    this.config,
    this.lastError,
  });

  factory RfidReaderState.initial() =>
      const RfidReaderState(status: ReaderStatus.offline);

  final ReaderStatus status;
  final ReaderConfig? config;
  final String? lastError;

  RfidReaderState copyWith({
    ReaderStatus? status,
    ReaderConfig? config,
    String? lastError,
    bool clearError = false,
  }) {
    return RfidReaderState(
      status: status ?? this.status,
      config: config ?? this.config,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

final rfidReaderRegistryProvider = Provider<RfidReaderRegistry>(
  (_) => const RfidReaderRegistry(),
);

/// How long a connect may stay [ReaderStatus.connecting] before a new config
/// replaces it anyway (see `RfidReaderController._awaitConnectSettled`).
final readerConnectSettleTimeoutProvider = Provider<Duration>(
  (_) => const Duration(seconds: 20),
);

final rfidReaderControllerProvider =
    NotifierProvider<RfidReaderController, RfidReaderState>(
  RfidReaderController.new,
);

/// Single source of truth for the active reader.
///
/// Owns the [RfidReader] instance, mirrors its status into Riverpod state,
/// and re-broadcasts the raw event stream via [eventsProvider] for screens
/// that need tag-level updates (cart, debug overlays, etc.).
class RfidReaderController extends Notifier<RfidReaderState> {
  RfidReader? _reader;
  StreamSubscription<ReaderEvent>? _eventSub;
  final StreamController<ReaderEvent> _eventBus = StreamController.broadcast();

  Stream<ReaderEvent> get events => _eventBus.stream;

  /// Config applies run one at a time (see [_serialized]).
  Future<void> _applyQueue = Future<void>.value();

  @override
  RfidReaderState build() {
    ref.onDispose(() async {
      await _eventSub?.cancel();
      await _reader?.dispose();
      await _eventBus.close();
    });
    return RfidReaderState.initial();
  }

  /// Initialize the reader from the kiosk's server config and connect.
  ///
  /// This is the source of truth for reader settings: the config comes from
  /// `kiosk.rfid_config` on every boot (after login / session-restore), so the
  /// server always wins and overrides any prior runtime state. Local [Save]
  /// changes (see [applyConfig]) are runtime-only and do NOT survive a restart —
  /// the next boot re-initializes from the server here.
  ///
  /// No-op (skips connecting) when the server config has no host, so an
  /// unconfigured kiosk doesn't dial a blank address.
  ///
  /// Boot applies the cached kiosk first and the freshly fetched one right
  /// after; when both carry the same reader config the connection made for
  /// the first is kept rather than torn down and redialled.
  Future<void> initFromServer(ReaderConfig config) => _serialized(() async {
    if (config.host.isEmpty) {
      AppLogger.instance.i(
        'RFID: server rfid_config has no host; loading without connect',
      );
      await _swapReader(config);
      return;
    }
    final status = state.status;
    if (_reader != null &&
        state.config == config &&
        (status.isConnected || status == ReaderStatus.connecting)) {
      AppLogger.instance.i(
        'RFID: server rfid_config unchanged; keeping the connection',
      );
      return;
    }
    await _applyConfig(config, connect: true);
  });

  /// Drop the reader altogether: the kiosk scans barcodes only (see
  /// `KioskScanMode.barcode`), so no reader is connected or kept.
  ///
  /// Disconnects a reader an earlier config connected (e.g. the cached kiosk
  /// was in RFID mode and the fresh one is not) and returns the controller to
  /// its initial, reader-less state. Waits for an in-flight connect to settle
  /// first, for the same reason [applyConfig] does. Idempotent; never throws.
  Future<void> release() => _serialized(() async {
    await _awaitConnectSettled();
    final reader = _reader;
    if (reader == null) return;
    _reader = null;
    await _eventSub?.cancel();
    _eventSub = null;
    try {
      await reader.disconnect();
    } catch (e, st) {
      AppLogger.instance.w(
        'RFID release: disconnect failed',
        error: e,
        stackTrace: st,
      );
    }
    await reader.dispose();
    state = RfidReaderState.initial();
    AppLogger.instance.i('RFID: reader released (barcode-only kiosk)');
  });

  /// Apply [config] to the active reader for the current runtime only, then
  /// optionally connect.
  ///
  /// This is the [Save]/connect path from the settings screen. It updates the
  /// in-memory state and swaps the active reader, but does NOT persist anywhere:
  /// after a restart the config is re-loaded from the server (see
  /// [initFromServer]), overriding these local changes.
  Future<void> applyConfig(ReaderConfig config, {bool connect = true}) =>
      _serialized(() => _applyConfig(config, connect: connect));

  Future<void> _applyConfig(
    ReaderConfig config, {
    required bool connect,
  }) async {
    await _awaitConnectSettled();
    await _swapReader(config);
    if (connect) {
      await _connectInternal(config);
    }
  }

  /// Run [op] after every earlier config apply has finished, so two applies
  /// never interleave (each swaps the reader out from under the other).
  Future<void> _serialized(Future<void> Function() op) {
    final run = _applyQueue.then((_) => op());
    _applyQueue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Wait (bounded by [readerConnectSettleTimeoutProvider]) until an in-flight
  /// connect has finished — connected or failed.
  ///
  /// The native connect returns before the reader is set up. Tearing the
  /// reader down mid-setup leaves it holding a dead LLRP session, and it then
  /// refuses every new connect (`A_Client_Initiated_Connection_Already_Exists`)
  /// until that session times out or the reader reboots.
  Future<void> _awaitConnectSettled() async {
    const step = Duration(milliseconds: 100);
    final limit = ref.read(readerConnectSettleTimeoutProvider);
    for (
      var waited = Duration.zero;
      state.status == ReaderStatus.connecting && waited < limit;
      waited += step
    ) {
      await Future<void>.delayed(step);
    }
  }

  /// Tear down the current reader and stand up a fresh one for [config]'s
  /// vendor, mirroring the config into state. Does not connect.
  Future<void> _swapReader(ReaderConfig config) async {
    await _eventSub?.cancel();
    await _reader?.dispose();

    final reader = ref.read(rfidReaderRegistryProvider).create(config.vendor);
    _reader = reader;
    _eventSub = reader.events.listen(_handleEvent);

    state = state.copyWith(config: config, clearError: true);
  }

  Future<void> connect() async {
    final cfg = state.config;
    if (cfg == null) {
      throw StateError('No reader config — call applyConfig first');
    }
    await _connectInternal(cfg);
  }

  Future<void> _connectInternal(ReaderConfig cfg) async {
    state = state.copyWith(status: ReaderStatus.connecting, clearError: true);
    try {
      await _reader!.connect(cfg);
    } catch (e, st) {
      AppLogger.instance.e('RFID connect failed', error: e, stackTrace: st);
      state = state.copyWith(
        status: ReaderStatus.error,
        lastError: e.toString(),
      );
    }
  }

  Future<void> disconnect() async {
    await _reader?.disconnect();
  }

  /// Abort an in-flight connect attempt. Takes effect immediately instead of
  /// waiting out the connect timeout (e.g. after a wrong host/IP was entered).
  Future<void> cancelConnect() async {
    await _reader?.cancelConnect();
  }

  /// Start inventory. When [activation] is omitted, the current config's
  /// [ReaderConfig.cartActivation] is used; pass [CartActivation.disabled] to
  /// force a continuous read regardless of config.
  ///
  /// A failed/crashed start is surfaced as [ReaderStatus.error] with the failure
  /// in [RfidReaderState.lastError] instead of propagating as an unhandled async
  /// error, so the cart can show an "out of service" state. The native driver
  /// may also emit its own error event; either path lands on `error`.
  Future<void> startInventory([CartActivation? activation]) async {
    final reader = _reader;
    if (reader == null) return;
    final effective = activation ?? state.config?.cartActivation;
    try {
      await reader.startInventory(effective);
    } catch (e, st) {
      AppLogger.instance
          .e('RFID startInventory failed', error: e, stackTrace: st);
      state = state.copyWith(
        status: ReaderStatus.error,
        lastError: e.toString(),
      );
    }
  }

  /// Stop inventory (native side guarantees RF off). Never throws: callers
  /// fire-and-forget this on screen exit, so a platform failure is logged
  /// instead of surfacing as an unhandled async error.
  Future<void> stopInventory() async {
    final reader = _reader;
    if (reader == null) return;
    try {
      await reader.stopInventory();
    } catch (e, st) {
      AppLogger.instance.w('RFID stopInventory failed', error: e, stackTrace: st);
    }
  }

  /// Deactivate paid tags by writing [hexWord] into EPC word [wordPointer] of
  /// every EPC in [epcs] (the post-payment "mark sold" pass).
  ///
  /// The native driver pauses inventory for the write and resumes it after.
  /// Returns one [TagWriteResult] per EPC. Throws [StateError] if no reader is
  /// connected and [UnimplementedError] if the reader can't write; callers
  /// should treat both as "deactivation unavailable" and surface it to staff.
  Future<List<TagWriteResult>> writeEpcs(
    List<String> epcs, {
    required String hexWord,
    int wordPointer = 2,
  }) async {
    final reader = _reader;
    if (reader == null) {
      throw StateError('No reader connected — cannot deactivate tags');
    }
    return reader.writeEpcWord(epcs, hexWord: hexWord, wordPointer: wordPointer);
  }

  /// Bulk, parallel rewrite of one EPC word on every matching tag (see
  /// [RfidReader.rewriteEpcWords]). Throws [StateError] if no reader is set up.
  Future<List<TagWriteResult>> rewriteEpcWords(
    List<EpcWordRewrite> rewrites, {
    required Set<String> expected,
    int wordPointer = 2,
    Duration window = const Duration(seconds: 5),
  }) async {
    final reader = _reader;
    if (reader == null) {
      throw StateError('No reader connected — cannot rewrite tags');
    }
    return reader.rewriteEpcWords(
      rewrites,
      expected: expected,
      wordPointer: wordPointer,
      window: window,
    );
  }

  void _handleEvent(ReaderEvent event) {
    switch (event) {
      case ReaderStatusEvent(:final status, :final message):
        state = state.copyWith(
          status: status,
          lastError: message != null && status == ReaderStatus.error
              ? message
              : state.lastError,
        );
      case ReaderErrorEvent(:final message, :final fatal):
        state = state.copyWith(
          status: fatal ? ReaderStatus.offline : ReaderStatus.error,
          lastError: message,
        );
      case ReaderTagsEvent():
      case ReaderWriteEvent():
        // Pass-through; consumers subscribe to [events].
        break;
    }
    _eventBus.add(event);
  }
}

/// Broadcast stream of all reader events (status + tags + errors).
final rfidReaderEventsProvider = StreamProvider<ReaderEvent>((ref) {
  final controller = ref.watch(rfidReaderControllerProvider.notifier);
  return controller.events;
});
