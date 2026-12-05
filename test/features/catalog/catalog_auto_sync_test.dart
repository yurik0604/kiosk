import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/router/kiosk_idle_provider.dart';
import 'package:kiosk/src/features/auth/data/auth_controller.dart';
import 'package:kiosk/src/features/auth/domain/auth_state.dart';
import 'package:kiosk/src/features/catalog/data/catalog_service.dart';
import 'package:kiosk/src/features/catalog/data/catalog_sync_controller.dart';
import 'package:kiosk/src/features/catalog/domain/catalog.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_download_info.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_sync_models.dart';
import 'package:kiosk/src/features/group/data/group_controller.dart';
import 'package:kiosk/src/features/group/domain/group.dart';
import 'package:kiosk/src/features/group/domain/group_state.dart';

/// A server catalog newer than the local one, and a download that succeeds.
/// Counts the imports so a test can tell whether a sync ran.
class _FakeCatalogService implements CatalogService {
  _FakeCatalogService({required this.serverUpdatedAt});

  DateTime serverUpdatedAt;
  DateTime? localUpdatedAt = DateTime.utc(2026, 12, 1);
  int imports = 0;

  Catalog get _catalog => Catalog(
    id: 1,
    tenantId: 3,
    groupId: 7,
    groupName: 'Demo',
    fileInfo: const CatalogFileInfo(etag: 'new', filePath: 'c', fileSize: 1),
    totalItems: 10,
    createdAt: DateTime.utc(2026),
    updatedAt: serverUpdatedAt,
  );

  @override
  Future<Catalog> getCatalog({
    required int groupId,
    required String? tenantSlug,
  }) async => _catalog;

  @override
  Future<DateTime?> getLastSyncDate() async => localUpdatedAt;

  @override
  Future<DateTime?> getCatalogUpdatedAt() async => localUpdatedAt;

  @override
  int itemCount() => 10;

  @override
  bool needsSyncWithValues(
    DateTime serverUpdatedAt,
    DateTime? localSyncDate,
    DateTime? localUpdatedAt,
  ) => localUpdatedAt == null || serverUpdatedAt.isAfter(localUpdatedAt);

  @override
  Future<CatalogFileInfo?> getStoredFileInfo() async =>
      const CatalogFileInfo(etag: 'old', filePath: 'c', fileSize: 1);

  @override
  Future<CatalogDownloadInfo?> getCatalogDownloadUrl({
    required int groupId,
    required String? tenantSlug,
  }) async =>
      const CatalogDownloadInfo(downloadUrl: 'u', fileSize: 1, etag: 'new');

  @override
  Future<CatalogSyncResult> updateCatalogFromJsonlGz({
    required CatalogDownloadInfo downloadInfo,
    int? expectedItemCount,
    void Function(
      CatalogSyncStatus status, {
      String? message,
      double? progress,
    })?
    onStatusChange,
  }) async {
    imports++;
    return const CatalogSyncResult(success: true, itemsProcessed: 10);
  }

  @override
  Future<void> savePostSyncMetadata(
    DateTime? updatedAt,
    CatalogFileInfo? fileInfo, {
    String? downloadEtag,
  }) async => localUpdatedAt = updatedAt;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Group extends GroupController {
  @override
  GroupStateData build() => GroupStateData.ready(
    Group.fromJson({'id': 7, 'tenant_id': 3, 'name': 'Demo'}),
  );
}

class _Auth extends AuthController {
  @override
  AuthStateData build() => const AuthStateData.unauthenticated();
}

class _Idle extends Notifier<bool> {
  _Idle(this._initial);

  final bool _initial;

  @override
  bool build() => _initial;

  void set(bool idle) => state = idle;
}

final _idle = NotifierProvider<_Idle, bool>(() => _Idle(true));

ProviderContainer _container(_FakeCatalogService service, {bool idle = true}) {
  final container = ProviderContainer(
    overrides: [
      catalogServiceProvider.overrideWithValue(service),
      groupControllerProvider.overrideWith(_Group.new),
      authControllerProvider.overrideWith(_Auth.new),
      _idle.overrideWith(() => _Idle(idle)),
      kioskIdleProvider.overrideWith((ref) => ref.watch(_idle)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('downloads a newer catalog right away when the kiosk is idle', () async {
    final service = _FakeCatalogService(
      serverUpdatedAt: DateTime.utc(2026, 12, 5),
    );
    final container = _container(service);

    await container
        .read(catalogSyncControllerProvider.notifier)
        .requestAutoSync(reason: 'test');
    await _settle();

    expect(service.imports, 1);
    expect(
      container.read(catalogSyncControllerProvider).isUpdateAvailable,
      isFalse,
    );
  });

  test('waits for the kiosk to be idle, then downloads', () async {
    final service = _FakeCatalogService(
      serverUpdatedAt: DateTime.utc(2026, 12, 5),
    );
    final container = _container(service, idle: false);
    final controller = container.read(catalogSyncControllerProvider.notifier);

    await controller.requestAutoSync(reason: 'test');
    await _settle();
    expect(service.imports, 0, reason: 'a shopper may be mid-session');

    container.read(_idle.notifier).set(true);
    controller.runPendingAutoSync();
    await _settle();
    expect(service.imports, 1);

    controller.runPendingAutoSync();
    await _settle();
    expect(service.imports, 1, reason: 'the pending update ran once');
  });

  test('does nothing when the catalog is already current', () async {
    final service = _FakeCatalogService(
      serverUpdatedAt: DateTime.utc(2026, 11, 1),
    );
    final container = _container(service);

    await container
        .read(catalogSyncControllerProvider.notifier)
        .requestAutoSync(reason: 'test');
    await _settle();

    expect(service.imports, 0);
  });

  test('requests that arrive while one is checking share it', () async {
    final service = _FakeCatalogService(
      serverUpdatedAt: DateTime.utc(2026, 12, 5),
    );
    final container = _container(service);
    final controller = container.read(catalogSyncControllerProvider.notifier);

    await Future.wait([
      controller.requestAutoSync(reason: 'push'),
      controller.requestAutoSync(reason: 'resume'),
    ]);
    await _settle();

    expect(service.imports, 1);
  });
}
