import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../auth/data/auth_controller.dart';
import '../../catalog/data/catalog_sync_controller.dart';
import '../../group/data/group_controller.dart';
import '../domain/server_event.dart';
import 'push_messaging_service.dart';

final _log = AppLogger.instance;

/// Routes each [ServerEvent] to the feature that acts on it. Read once at
/// boot to start listening.
///
/// Events for another tenant or group are dropped first. The `switch` below
/// is exhaustive over the sealed [ServerEvent], so a new event type doesn't
/// compile until it's handled here.
final serverEventDispatcherProvider = Provider<void>((ref) {
  final subscription = ref
      .read(pushMessagingServiceProvider)
      .events
      .listen((event) => _dispatch(ref, event));
  ref.onDispose(subscription.cancel);
});

void _dispatch(Ref ref, ServerEvent event) {
  final concerned = event.concerns(
    tenantId: ref.read(authControllerProvider).user?.tenantId,
    groupId: ref.read(groupControllerProvider).groupId,
  );
  if (!concerned) {
    _log.d('Push: $event is for another tenant or group — ignored');
    return;
  }

  final catalog = ref.read(catalogSyncControllerProvider.notifier);
  switch (event) {
    case CatalogUpdatedEvent():
      catalog.requestAutoSync(reason: 'catalog_updated push');
    case MessagesDroppedEvent():
      // Events were lost: re-check everything they keep up to date.
      catalog.requestAutoSync(reason: 'missed push messages');
    case UnknownServerEvent():
      _log.d('Push: no handler for "${event.type}" — ignored');
  }
}
