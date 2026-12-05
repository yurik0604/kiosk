import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/server_event.dart';

final _log = AppLogger.instance;

/// The app's one connection to Firebase Cloud Messaging.
final pushMessagingServiceProvider = Provider<PushMessagingService>((ref) {
  final service = PushMessagingService();
  ref.onDispose(service.dispose);
  return service;
});

/// Receives the backend's FCM data messages and turns them into
/// [ServerEvent]s.
///
/// The kiosk only consumes data messages while it runs — it shows no system
/// notifications, so it asks for no notification permission and registers no
/// background handler. Anything that changed while the app wasn't running is
/// picked up by the checks it makes on startup and when it resumes.
class PushMessagingService {
  final _events = StreamController<ServerEvent>.broadcast();
  final _tokens = StreamController<String>.broadcast();
  final _subscriptions = <StreamSubscription<Object?>>[];

  String? _token;
  Future<bool>? _starting;

  /// Events from the server, in arrival order.
  Stream<ServerEvent> get events => _events.stream;

  /// Every FCM token this device gets: the first one once [start] succeeds,
  /// then each rotation. Register each with the backend.
  Stream<String> get tokens => _tokens.stream;

  /// The current FCM token; null until [start] succeeds.
  String? get token => _token;

  /// FCM's message type for "your queued messages were deleted".
  static const _deletedMessageType = 'deleted';

  /// Connects to Firebase with [options] and starts receiving messages.
  /// Returns whether push is available. Never throws: a device without
  /// working Google Play services, or no network at boot, just runs without
  /// push. Safe to call more than once (later calls share the first).
  Future<bool> start(FirebaseOptions options) => _starting ??= _start(options);

  Future<bool> _start(FirebaseOptions options) async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      final messaging = FirebaseMessaging.instance;

      _subscriptions
        ..add(FirebaseMessaging.onMessage.listen(_onMessage))
        ..add(messaging.onTokenRefresh.listen(_setToken));

      final token = await messaging.getToken();
      if (token == null) {
        _log.w('Push: no FCM token — running without push');
        return false;
      }
      _setToken(token);
      _log.i('Push: ready (project ${options.projectId})');
      return true;
    } catch (e, st) {
      _log.w(
        'Push: unavailable — running without it',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  void _setToken(String token) {
    if (token == _token) return;
    _token = token;
    _tokens.add(token);
  }

  void _onMessage(RemoteMessage message) {
    if (message.messageType == _deletedMessageType) {
      _log.w('Push: FCM dropped queued messages — resyncing');
      _events.add(const MessagesDroppedEvent());
      return;
    }
    final event = ServerEvent.fromData(message.data);
    if (event == null) {
      _log.d('Push: ignoring message ${message.messageId} without a type');
      return;
    }
    _log.i('Push: received $event');
    _events.add(event);
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _events.close();
    await _tokens.close();
  }
}
