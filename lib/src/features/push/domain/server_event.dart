/// A server→kiosk push event, parsed from an FCM data message.
///
/// The backend sends data-only messages whose `type` names the event (the
/// backend's `core.push.MessageType`); every value in the payload is a string.
/// [ServerEvent.fromData] turns one into a typed event, and
/// `serverEventDispatcherProvider` routes each type to the feature that acts
/// on it.
///
/// To support a new event:
///  1. add a subclass here that parses its payload,
///  2. map its wire `type` in [ServerEvent.fromData],
///  3. handle it in the dispatcher's `switch` (exhaustive over this sealed
///     class, so the compiler points at the one place left to wire).
library;

sealed class ServerEvent {
  const ServerEvent(this.data);

  /// The raw FCM data payload, kept for logs and fields not yet parsed.
  final Map<String, String> data;

  /// The wire `type` (e.g. `catalog_updated`).
  String get type => data['type'] ?? '';

  /// The tenant the event belongs to, when it says.
  int? get tenantId => _int('tenant_id');

  /// The group the event belongs to, when it says.
  int? get groupId => _int('group_id');

  int? _int(String key) => int.tryParse(data[key] ?? '');

  /// Parses an FCM data payload. Null when it carries no `type` (not one of
  /// ours); [UnknownServerEvent] for a type this kiosk doesn't handle yet.
  static ServerEvent? fromData(Map<String, dynamic> raw) {
    // FCM delivers strings; normalize so parsers never see another type.
    final data = {
      for (final MapEntry(:key, :value) in raw.entries)
        if (value != null) key: value.toString(),
    };
    final type = data['type'];
    if (type == null || type.isEmpty) return null;
    return switch (type) {
      CatalogUpdatedEvent.wireType => CatalogUpdatedEvent(data),
      _ => UnknownServerEvent(data),
    };
  }

  /// Whether the event concerns this kiosk: a tenant or group it names must
  /// match the kiosk's own. An event that names neither concerns everyone.
  bool concerns({required int? tenantId, required int? groupId}) {
    final eventTenant = this.tenantId;
    if (eventTenant != null && tenantId != null && eventTenant != tenantId) {
      return false;
    }
    final eventGroup = this.groupId;
    if (eventGroup != null && groupId != null && eventGroup != groupId) {
      return false;
    }
    return true;
  }

  @override
  String toString() => '$runtimeType(type: $type, group: $groupId)';
}

/// `catalog_updated` — a group's catalog was re-imported and its new file is
/// ready to download. Payload: `catalog_id`, `group_id`, `tenant_id`,
/// `total_items`, `etag`, `updated_at` (and the file's path and size).
final class CatalogUpdatedEvent extends ServerEvent {
  const CatalogUpdatedEvent(super.data);

  static const wireType = 'catalog_updated';

  int? get catalogId => _int('catalog_id') ?? _int('entity_id');

  int? get totalItems => _int('total_items');

  String? get etag {
    final value = data['etag'];
    return value == null || value.isEmpty ? null : value;
  }

  DateTime? get updatedAt => DateTime.tryParse(data['updated_at'] ?? '');
}

/// FCM dropped this device's queued messages (offline too long, or too many
/// piled up), so some events were missed. Not sent by the server: raised
/// locally, and handled by re-checking everything events keep up to date.
final class MessagesDroppedEvent extends ServerEvent {
  const MessagesDroppedEvent() : super(const {});
}

/// A `type` this kiosk doesn't handle (e.g. one meant for the mobile app).
final class UnknownServerEvent extends ServerEvent {
  const UnknownServerEvent(super.data);
}
