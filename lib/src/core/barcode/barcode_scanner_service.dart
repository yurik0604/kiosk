import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';
import 'barcode_burst_decoder.dart';

final _log = AppLogger.instance;

/// A screen's (or dialog's) hold on the scans; [release] it when it leaves.
class BarcodeScanClaim {
  BarcodeScanClaim._(this._service, this._handler);

  final BarcodeScannerService _service;
  final void Function(String code) _handler;
  bool _released = false;

  /// Stops receiving scans; an earlier claim receives them again. Idempotent.
  void release() {
    if (_released) return;
    _released = true;
    _service._claims.remove(this);
  }
}

/// The kiosk's USB barcode scanner, listened to for the whole run.
///
/// Started at app init (see `main.dart`), it captures the scanner's key bursts
/// anywhere in the app — even when no text field is focused — and hands each
/// decoded barcode to the most recent [claim]: the screen or dialog on top
/// (the cart adds the item, the catalog searches for it, …). With no claim the
/// scan is dropped, so a scan never lands on a screen that didn't ask for it.
class BarcodeScannerService {
  BarcodeScannerService({HardwareKeyboard? keyboard})
    : _keyboard = keyboard ?? HardwareKeyboard.instance {
    _decoder = BarcodeBurstDecoder(onScan: _dispatch);
  }

  final HardwareKeyboard _keyboard;
  late final BarcodeBurstDecoder _decoder;
  final List<BarcodeScanClaim> _claims = [];
  bool _started = false;

  /// Begins listening to the keyboard. Idempotent.
  void start() {
    if (_started) return;
    _started = true;
    _keyboard.addHandler(_decoder.handleKey);
    _log.i('BarcodeScanner: listening');
  }

  /// Stops listening and drops any half-read scan. Idempotent.
  void stop() {
    if (!_started) return;
    _started = false;
    _keyboard.removeHandler(_decoder.handleKey);
    _decoder.dispose();
  }

  /// Routes scans to [onScan] until the returned claim is released, ahead of
  /// every earlier claim.
  BarcodeScanClaim claim(void Function(String code) onScan) {
    final claim = BarcodeScanClaim._(this, onScan);
    _claims.add(claim);
    return claim;
  }

  /// Delivers a decoded [code] as if it was scanned (tests, diagnostics).
  void deliver(String code) => _dispatch(code);

  void _dispatch(String code) {
    if (_claims.isEmpty) {
      _log.d('BarcodeScanner: scan="$code" — no screen takes scans; dropped');
      return;
    }
    _log.d('BarcodeScanner: scan="$code"');
    _claims.last._handler(code);
  }
}

/// The app-wide barcode scanner, listening from the moment it is first read.
final barcodeScannerServiceProvider = Provider<BarcodeScannerService>((ref) {
  final service = BarcodeScannerService()..start();
  ref.onDispose(service.stop);
  return service;
});
