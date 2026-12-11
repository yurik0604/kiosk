import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/catalog/data/catalog_sync_controller.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_state.dart';
import 'package:kiosk/src/features/kiosk/data/kiosk_controller.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_catalog_config.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_scan_mode.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_state.dart';
import 'package:kiosk/src/features/session/data/session_controller.dart';

final _shirt = CatalogItem(
  catalogId: 1,
  barcode: '7290000000017',
  barcode1: 'ALT-SHIRT',
  name: 'Shirt',
  model: 'SH-1',
  price: 99.9,
);

final _tote = CatalogItem(
  catalogId: 9,
  barcode: '7290012345678',
  barcode1: 'ALT-TOTE',
  name: 'Small tote',
  model: 'TOTE-S',
  price: 1.2,
);

/// Only the lookup the barcode path uses; anything else fails loudly.
class _FakeCatalog implements CatalogRepository {
  _FakeCatalog(this.items);

  final List<CatalogItem> items;

  @override
  CatalogItem? findByAnyBarcode(String barcode) => items
      .where((i) => i.barcode == barcode || i.barcode1 == barcode)
      .firstOrNull;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeKioskController extends KioskController {
  _FakeKioskController(this._json);

  final Map<String, dynamic> _json;

  @override
  KioskStateData build() => KioskStateData.ready(Kiosk.fromJson(_json));
}

class _IdleCatalogSync extends CatalogSyncController {
  @override
  CatalogState build() => const CatalogState();
}

ProviderContainer _container({
  KioskBagsConfig bags = KioskBagsConfig.none,
  String? scanMode,
}) {
  final container = ProviderContainer(
    overrides: [
      kioskControllerProvider.overrideWith(
        () => _FakeKioskController({
          'id': 3,
          'effective_bags': {...bags.toJson(), 'source': 'group'},
          'scan_mode': ?scanMode,
        }),
      ),
      catalogSyncControllerProvider.overrideWith(_IdleCatalogSync.new),
      catalogRepositoryProvider.overrideWithValue(
        _FakeCatalog([_shirt, _tote]),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('SessionController.addByBarcode', () {
    test('adds one line per scan of a catalog item', () {
      final container = _container();
      final session = container.read(sessionControllerProvider.notifier);

      expect(session.addByBarcode(_shirt.barcode), BarcodeScanOutcome.added);
      expect(
        session.addByBarcode(' ${_shirt.barcode}\n'),
        BarcodeScanOutcome.added,
      );

      final items = container.read(sessionControllerProvider).items;
      expect(items, hasLength(2));
      expect(items.every((i) => i.item.barcode == _shirt.barcode), isTrue);
      expect(items.every((i) => i.epc == null && !i.isBag), isTrue);
      expect(items.first.lineId, isNot(items.last.lineId));
      expect(container.read(sessionControllerProvider).startedAt, isNotNull);
    });

    test('finds an item by an alternate barcode', () {
      final container = _container();
      final outcome = container
          .read(sessionControllerProvider.notifier)
          .addByBarcode('ALT-SHIRT');
      expect(outcome, BarcodeScanOutcome.added);
      expect(
        container.read(sessionControllerProvider).items.single.item,
        same(_shirt),
      );
    });

    test('an unknown barcode leaves the cart unchanged', () {
      final container = _container();
      final session = container.read(sessionControllerProvider.notifier);
      expect(session.addByBarcode('NOPE-123'), BarcodeScanOutcome.notFound);
      expect(session.addByBarcode('   '), BarcodeScanOutcome.notFound);
      expect(container.read(sessionControllerProvider).isEmpty, isTrue);
    });

    test('a bag barcode adds that bag, also by its alternate barcode', () {
      final container = _container(
        bags: KioskBagsConfig(
          enabled: true,
          items: [KioskBagConfig.catalog(_tote.barcode)],
        ),
      );
      final session = container.read(sessionControllerProvider.notifier);

      expect(session.addByBarcode(_tote.barcode), BarcodeScanOutcome.bagAdded);
      expect(session.addByBarcode('ALT-TOTE'), BarcodeScanOutcome.bagAdded);

      final state = container.read(sessionControllerProvider);
      expect(state.bagCount, 2);
      expect(state.countOfBagBarcode(_tote.barcode), 2);
    });

    test(
      'a kiosk-defined bag (not in the catalog) is added by its barcode',
      () {
        final container = _container(
          bags: const KioskBagsConfig(
            enabled: true,
            items: [
              KioskBagConfig(
                source: KioskBagSource.kiosk,
                barcode: 'BAG-L',
                name: 'Large paper bag',
                price: 0.5,
              ),
            ],
          ),
        );
        final outcome = container
            .read(sessionControllerProvider.notifier)
            .addByBarcode('BAG-L');
        expect(outcome, BarcodeScanOutcome.bagAdded);
        expect(container.read(sessionControllerProvider).bagCount, 1);
      },
    );

    test('a switched-off bag scans as an ordinary catalog item', () {
      final container = _container(
        bags: KioskBagsConfig(items: [KioskBagConfig.catalog(_tote.barcode)]),
      );
      final outcome = container
          .read(sessionControllerProvider.notifier)
          .addByBarcode(_tote.barcode);
      expect(outcome, BarcodeScanOutcome.added);
      expect(container.read(sessionControllerProvider).bagCount, 0);
    });
  });

  group('kioskScanModeProvider', () {
    test("follows the kiosk's scan_mode", () {
      expect(
        _container(scanMode: 'barcode').read(kioskScanModeProvider),
        KioskScanMode.barcode,
      );
      expect(_container().read(kioskScanModeProvider), KioskScanMode.rfid);
    });
  });
}
