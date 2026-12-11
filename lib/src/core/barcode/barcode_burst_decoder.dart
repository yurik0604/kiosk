import 'dart:async';

import 'package:flutter/services.dart';

/// Turns the key events of a USB HID barcode scanner (which behaves like a
/// fast keyboard) into whole barcodes.
///
/// A scanner emits a barcode's characters in a rapid burst (typically well
/// under [maxInterKeyGap] apart), usually terminated by Enter. The inter-key
/// timing tells a scan from a human typing: a slower key starts a new burst.
/// A scanner that sends no terminator is committed after [idleFlush] of quiet.
class BarcodeBurstDecoder {
  BarcodeBurstDecoder({
    required this.onScan,
    this.minLength = 3,
    this.maxInterKeyGap = const Duration(milliseconds: 120),
    this.idleFlush = const Duration(milliseconds: 200),
  });

  /// Called with each decoded barcode.
  final void Function(String code) onScan;

  /// Shortest burst taken as a scan; anything shorter is dropped.
  final int minLength;

  /// Keys closer together than this belong to the same burst. Deliberately
  /// generous so slower scanners still register as one scan.
  final Duration maxInterKeyGap;

  /// With no terminator, the burst is committed after this much quiet.
  final Duration idleFlush;

  final StringBuffer _buffer = StringBuffer();
  Duration? _lastEventTime;
  Timer? _idleTimer;

  /// Feeds one key event. Always returns false, so the event still reaches a
  /// focused text field (the shape of a [HardwareKeyboard] handler).
  bool handleKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;

    final now = event.timeStamp;
    final last = _lastEventTime;
    if (last != null && now - last > maxInterKeyGap) _reset();
    _lastEventTime = now;

    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _commit();
      return false;
    }

    final char = event.character;
    if (char != null && char.isNotEmpty && !_isControlChar(char)) {
      _buffer.write(char);
      _idleTimer?.cancel();
      _idleTimer = Timer(idleFlush, _commit);
    }
    return false;
  }

  /// Drops any half-read burst and its pending flush.
  void dispose() => _reset();

  void _reset() {
    _buffer.clear();
    _lastEventTime = null;
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _commit() {
    final code = _buffer.toString().trim();
    _reset();
    if (code.length >= minLength) onScan(code);
  }

  static bool _isControlChar(String s) {
    final code = s.codeUnitAt(0);
    return code < 0x20 || code == 0x7f;
  }
}
