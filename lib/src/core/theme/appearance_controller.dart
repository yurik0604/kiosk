import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/secure_storage.dart';
import '../config/app_config.dart';
import '../logging/app_logger.dart';
import 'accent_color.dart';

final _log = AppLogger.instance;

/// Where the Appearance choice is kept. Overridable in tests.
final appearanceStorageProvider = Provider<SecureStorage>(
  (ref) => SecureStorage(),
);

/// The Appearance primary color, kept on this device across restarts.
///
/// Starts at [AccentColor.fallback]; [load] it before the first frame (see
/// `main`) so a kiosk set to black doesn't boot blue and then switch.
class AppearanceController extends Notifier<AccentColor> {
  @override
  AccentColor build() => AccentColor.fallback;

  /// Restores the stored choice. A missing, unknown or unreadable value keeps
  /// the fallback.
  Future<void> load() async {
    try {
      final stored = await ref
          .read(appearanceStorageProvider)
          .read(AppConfig.appearanceAccentStorageKey);
      state = AccentColor.fromName(stored);
    } catch (e) {
      _log.w('Appearance: could not read the stored color: $e');
    }
  }

  /// Applies [accent] right away and keeps it for the next start.
  Future<void> setAccent(AccentColor accent) async {
    if (accent == state) return;
    state = accent;
    try {
      await ref
          .read(appearanceStorageProvider)
          .write(AppConfig.appearanceAccentStorageKey, accent.name);
    } catch (e) {
      _log.w('Appearance: could not store the color: $e');
    }
  }
}

final appearanceControllerProvider =
    NotifierProvider<AppearanceController, AccentColor>(
      AppearanceController.new,
    );
