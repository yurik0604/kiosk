import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';

final _log = AppLogger.instance;

final feedbackSoundProvider = Provider<FeedbackSound>((ref) => FeedbackSound());

/// Scanner-style tones for the shopper, played by the Android side over the
/// `kiosk/feedback_sound` channel: a short beep when an item goes into the
/// cart, a "not accepted" tone when a scan can't be used.
///
/// Fire-and-forget: a tone never blocks or fails the action it accompanies.
/// Silent off Android or when the platform side isn't registered.
class FeedbackSound {
  FeedbackSound({
    MethodChannel? channel,
    TargetPlatform? platform,
    DateTime Function()? clock,
  }) : _channel = channel ?? const MethodChannel('kiosk/feedback_sound'),
       _platform = platform,
       _clock = clock ?? DateTime.now;

  /// Items closer together than this share one beep: a handful of RFID tags
  /// dropped into the bin at once read within milliseconds of each other, and
  /// a burst of beeps would sound like a fault.
  static const Duration itemAddedGap = Duration(milliseconds: 250);

  final MethodChannel _channel;
  final TargetPlatform? _platform;
  final DateTime Function() _clock;

  DateTime? _lastItemAdded;

  bool get _isSupported =>
      !kIsWeb && (_platform ?? defaultTargetPlatform) == TargetPlatform.android;

  /// An item went into the cart.
  void itemAdded() {
    final now = _clock();
    final last = _lastItemAdded;
    if (last != null && now.difference(last) < itemAddedGap) return;
    _lastItemAdded = now;
    _play('itemAdded');
  }

  /// A scan was not accepted (e.g. an unknown barcode).
  void error() => _play('error');

  void _play(String method) {
    if (!_isSupported) return;
    _channel.invokeMethod<void>(method).catchError((Object e) {
      // MissingPluginException (no platform side) or PlatformException.
      _log.w('FeedbackSound: $method skipped: $e');
    });
  }
}
