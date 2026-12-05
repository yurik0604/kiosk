import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/push/domain/server_event.dart';

void main() {
  group('ServerEvent.fromData', () {
    test('parses catalog_updated with its typed fields', () {
      final event = ServerEvent.fromData({
        'type': 'catalog_updated',
        'entity_id': '12',
        'catalog_id': '12',
        'group_id': '7',
        'tenant_id': '3',
        'total_items': '1500',
        'etag': '"abc"',
        'updated_at': '2026-12-05T10:00:00+00:00',
      });

      expect(event, isA<CatalogUpdatedEvent>());
      final catalog = event! as CatalogUpdatedEvent;
      expect(catalog.catalogId, 12);
      expect(catalog.groupId, 7);
      expect(catalog.tenantId, 3);
      expect(catalog.totalItems, 1500);
      expect(catalog.etag, '"abc"');
      expect(catalog.updatedAt, DateTime.utc(2026, 12, 5, 10));
    });

    test('a type this kiosk does not handle is an UnknownServerEvent', () {
      final event = ServerEvent.fromData({'type': 'count_opened'});
      expect(event, isA<UnknownServerEvent>());
      expect(event!.type, 'count_opened');
    });

    test('a message without a type is not an event', () {
      expect(ServerEvent.fromData({'foo': 'bar'}), isNull);
      expect(ServerEvent.fromData({'type': ''}), isNull);
    });

    test('non-string values are normalized and nulls dropped', () {
      final event = ServerEvent.fromData({
        'type': 'catalog_updated',
        'group_id': 7,
        'etag': null,
      })!;
      expect(event.data, {'type': 'catalog_updated', 'group_id': '7'});
      expect(event.groupId, 7);
      expect((event as CatalogUpdatedEvent).etag, isNull);
    });
  });

  group('ServerEvent.concerns', () {
    final event = ServerEvent.fromData({
      'type': 'catalog_updated',
      'tenant_id': '3',
      'group_id': '7',
    })!;

    test('matches the kiosk tenant and group', () {
      expect(event.concerns(tenantId: 3, groupId: 7), isTrue);
    });

    test('another group or tenant is not this kiosk', () {
      expect(event.concerns(tenantId: 3, groupId: 8), isFalse);
      expect(event.concerns(tenantId: 4, groupId: 7), isFalse);
    });

    test('an event naming no scope concerns every kiosk', () {
      expect(
        const MessagesDroppedEvent().concerns(tenantId: 3, groupId: 7),
        isTrue,
      );
    });
  });
}
