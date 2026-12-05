import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/network/authed_api_client.dart';
import '../../auth/data/auth_controller.dart';
import 'push_messaging_service.dart';

final _log = AppLogger.instance;

/// Whether server push works on this kiosk.
enum PushStatus {
  /// Not started yet.
  idle,

  /// No Firebase settings for this environment (see `.env.example`).
  notConfigured,

  /// Configured, but FCM couldn't start (e.g. no Google Play services).
  unavailable,

  /// Receiving messages; the token is registered for the signed-in user.
  ready,
}

/// Starts server push and keeps this device's FCM token registered with the
/// backend for the signed-in kiosk user (`client_type` `kiosk`), so the
/// backend's events for the kiosk's group reach it. Re-registers when FCM
/// rotates the token and when another user signs in on the device.
final pushControllerProvider = NotifierProvider<PushController, PushStatus>(
  PushController.new,
);

class PushController extends Notifier<PushStatus> {
  PushMessagingService get _service => ref.read(pushMessagingServiceProvider);

  /// The user the current token was last registered for.
  int? _registeredUserId;
  String? _registeredToken;

  @override
  PushStatus build() {
    ref.listen(
      authControllerProvider.select(
        (s) => s.isAuthenticated ? s.user?.id : null,
      ),
      (_, userId) {
        if (userId == null) {
          _registeredUserId = null;
        } else {
          unawaited(_register());
        }
      },
    );
    final subscription = _service.tokens.listen((_) => _register());
    ref.onDispose(subscription.cancel);
    return PushStatus.idle;
  }

  /// Starts push for this environment. Call once at boot; never throws.
  Future<void> start() async {
    final options = AppConfig.firebaseOptions;
    if (options == null) {
      _log.i('Push: no Firebase settings for ENV=${AppConfig.env} — off');
      state = PushStatus.notConfigured;
      return;
    }
    final ok = await _service.start(options);
    // The token it got arrives on [PushMessagingService.tokens], whose
    // listener (see [build]) registers it.
    state = ok ? PushStatus.ready : PushStatus.unavailable;
  }

  /// Registers the current token for the signed-in user, once per
  /// (user, token) pair. A failure is logged and retried on the next sign-in
  /// or token rotation; push is best-effort and never blocks the kiosk.
  Future<void> _register() async {
    final token = _service.token;
    final auth = ref.read(authControllerProvider);
    final userId = auth.isAuthenticated ? auth.user?.id : null;
    if (token == null || userId == null) return;
    if (userId == _registeredUserId && token == _registeredToken) return;

    try {
      final response = await ref
          .read(authedApiClientProvider)
          .post(
            AppConfig.registerFcmEndpoint,
            body: {'fcm_token': token, 'client_type': AppConfig.fcmClientType},
          );
      if (response.statusCode == 200 || response.statusCode == 201) {
        _registeredUserId = userId;
        _registeredToken = token;
        _log.i('Push: device registered for user $userId');
      } else {
        _log.w('Push: registration failed — HTTP ${response.statusCode}');
      }
    } catch (e) {
      _log.w('Push: registration failed: $e');
    }
  }
}
