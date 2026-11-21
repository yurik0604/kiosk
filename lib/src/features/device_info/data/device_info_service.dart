import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/device_info.dart';

final _log = AppLogger.instance;

final deviceInfoServiceProvider = Provider<DeviceInfoService>(
  (ref) => DeviceInfoService(),
);

/// The device and graphics facts, read once: none of them change while the app
/// runs. Null off Android or when the platform side can't answer.
final deviceInfoProvider = FutureProvider<DeviceInfo?>(
  (ref) => ref.read(deviceInfoServiceProvider).getInfo(),
);

/// Reads [DeviceInfo] over the `kiosk/device_info` channel (Android only).
class DeviceInfoService {
  DeviceInfoService({MethodChannel? channel, TargetPlatform? platform})
    : _channel = channel ?? const MethodChannel('kiosk/device_info'),
      _platform = platform;

  final MethodChannel _channel;
  final TargetPlatform? _platform;

  bool get isSupported =>
      !kIsWeb && (_platform ?? defaultTargetPlatform) == TargetPlatform.android;

  Future<DeviceInfo?> getInfo() async {
    if (!isSupported) return null;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('getInfo');
      if (map == null) return null;
      final info = DeviceInfo.fromMap(map);
      _log.i('DeviceInfo: $info');
      return info;
    } on PlatformException catch (e) {
      _log.w('DeviceInfo: getInfo failed: ${e.message}');
      return null;
    } on MissingPluginException {
      _log.w('DeviceInfo: platform side not registered');
      return null;
    }
  }
}
