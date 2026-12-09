import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/catalog/data/catalog_sync_controller.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_state.dart';
import 'package:kiosk/src/features/kiosk/data/kiosk_controller.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_catalog_config.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_state.dart';
import 'package:kiosk/src/features/session/data/session_controller.dart';
import 'package:kiosk/src/features/session/data/shopping_bags_provider.dart';
import 'package:kiosk/src/features/session/domain/shopping_bag.dart';

const _kioskBag = KioskBagConfig(
  source: KioskBagSource.kiosk,
  barcode: 'BAG-L',
  name: 'Large paper bag',
  description: 'Reinforced handles',
  price: 0.5,
  imageUrl: 'https://cdn.example/bag.png',
);

final _catalogBag = CatalogItem(
  catalogId: 9,
  barcode: '7290012345678',
  name: 'Small tote',
  model: 'TOTE-S',
  price: 1.2,
);

/// Only the lookups the bag code uses; anything else fails the test loudly.
class _FakeCatalog implements CatalogRepository {
  _FakeCatalog(this.items);

  final List<CatalogItem> items;

  @override
  CatalogItem? findByAnyBarcode(String barcode) =>
      items.where((i) => i.barcode == barcode).firstOrNull;

  @override
  CatalogItem? randomAvailable({Set<String> exclude = const {}}) =>
      items.where((i) => !exclude.contains(i.barcode)).firstOrNull;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeKioskController extends KioskController {
  _FakeKioskController(this._bags);

  final KioskBagsConfig _bags;

  @override
  KioskStateData build() => KioskStateData.ready(
    Kiosk.fromJson({
      'id': 3,
      'effective_bags': {..._bags.toJson(), 'source': 'group'},
    }),
  );
}

class _IdleCatalogSync extends CatalogSyncController {
  @override
  CatalogState build() => const CatalogState();
}

ProviderContainer _container(
  KioskBagsConfig bags, {
  List<CatalogItem>? catalog,
}) {
  final container = ProviderContainer(
    overrides: [
      kioskControllerProvider.overrideWith(() => _FakeKioskController(bags)),
      catalogSyncControllerProvider.overrideWith(_IdleCatalogSync.new),
      catalogRepositoryProvider.overrideWithValue(
        _FakeCatalog(catalog ?? [_catalogBag]),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('ShoppingBag.resolve', () {
    CatalogItem? find(String barcode) =>
        barcode == _catalogBag.barcode ? _catalogBag : null;

    test('a catalog bag is the synced catalog item', () {
      final bags = ShoppingBag.resolve([
        KioskBagConfig.catalog(_catalogBag.barcode),
      ], findInCatalog: find);
      expect(bags.single.source, KioskBagSource.catalog);
      expect(identical(bags.single.item, _catalogBag), isTrue);
    });

    test('a kiosk-defined bag is built from its settings', () {
      final item = ShoppingBag.resolve([
        _kioskBag,
      ], findInCatalog: find).single.item;
      expect(item.barcode, 'BAG-L');
      expect(item.name, 'Large paper bag');
      expect(item.description, 'Reinforced handles');
      expect(item.price, 0.5);
      expect(item.imgUrl, 'https://cdn.example/bag.png');
      expect(item.catalogId, 0);
    });

    test(
      'a kiosk-defined bag without a model reports its barcode as model',
      () {
        final withModel = const KioskBagConfig(
          source: KioskBagSource.kiosk,
          barcode: 'B1',
          name: 'Bag',
          price: 1,
          model: 'ERP-77',
        );
        final bags = ShoppingBag.resolve([
          _kioskBag,
          withModel,
        ], findInCatalog: find);
        expect(bags.map((b) => b.item.model), ['BAG-L', 'ERP-77']);
      },
    );

    test('a kiosk-defined bag shows its English name in English only', () {
      const config = KioskBagConfig(
        source: KioskBagSource.kiosk,
        barcode: 'BAG-L',
        name: 'שקית נייר גדולה',
        nameEn: 'Large paper bag',
        price: 1.5,
      );
      final bag = ShoppingBag.resolve([config], findInCatalog: find).single;
      expect(bag.displayName(const Locale('en')), 'Large paper bag');
      expect(bag.displayName(const Locale('he')), 'שקית נייר גדולה');
      expect(bag.displayName(const Locale('ru')), 'שקית נייר גדולה');
      // The cart line, receipt and ERP keep the bag's own name.
      expect(bag.item.name, 'שקית נייר גדולה');
    });

    test('without an English name every language shows the bag name', () {
      final bag = ShoppingBag.resolve([_kioskBag], findInCatalog: find).single;
      expect(bag.displayName(const Locale('en')), 'Large paper bag');
      final catalog = ShoppingBag.resolve([
        KioskBagConfig.catalog(_catalogBag.barcode),
      ], findInCatalog: find).single;
      expect(catalog.displayName(const Locale('en')), 'Small tote');
    });

    test('keeps the configured order and skips a bag offered twice', () {
      final bags = ShoppingBag.resolve([
        _kioskBag,
        KioskBagConfig.catalog(_catalogBag.barcode),
        KioskBagConfig.catalog(_catalogBag.barcode),
      ], findInCatalog: find);
      expect(bags.map((b) => b.barcode), ['BAG-L', _catalogBag.barcode]);
    });

    test('a catalog bag missing from the catalog is left out and reported', () {
      final missing = <String>[];
      final bags = ShoppingBag.resolve(
        [const KioskBagConfig.catalog('NOPE'), _kioskBag],
        findInCatalog: find,
        onMissing: (c) => missing.add(c.barcode),
      );
      expect(bags.map((b) => b.barcode), ['BAG-L']);
      expect(missing, ['NOPE']);
    });
  });

  group('shoppingBagsProvider', () {
    test('offers the configured bags of both sources', () {
      final container = _container(
        KioskBagsConfig(
          enabled: true,
          items: [KioskBagConfig.catalog(_catalogBag.barcode), _kioskBag],
        ),
      );
      final bags = container.read(shoppingBagsProvider);
      expect(bags.map((b) => b.source), [
        KioskBagSource.catalog,
        KioskBagSource.kiosk,
      ]);
      expect(container.read(shoppingBagBarcodesProvider), {
        _catalogBag.barcode,
        'BAG-L',
      });
    });

    test('offers nothing while bags are switched off', () {
      final container = _container(
        const KioskBagsConfig(enabled: false, items: [_kioskBag]),
      );
      expect(container.read(shoppingBagsProvider), isEmpty);
    });
  });

  group('SessionController bags', () {
    late ProviderContainer container;
    late SessionController session;
    late List<ShoppingBag> bags;

    setUp(() {
      container = _container(
        KioskBagsConfig(
          enabled: true,
          items: [KioskBagConfig.catalog(_catalogBag.barcode), _kioskBag],
        ),
      );
      session = container.read(sessionControllerProvider.notifier);
      bags = container.read(shoppingBagsProvider);
    });

    SessionState state() => container.read(sessionControllerProvider);

    test('adds bag lines that count as bags and price like products', () {
      session.addBag(bags[0]);
      session.addBag(bags[1], qty: 2);

      expect(state().bagCount, 3);
      expect(state().countOfBagBarcode(_catalogBag.barcode), 1);
      expect(state().countOfBagBarcode('BAG-L'), 2);
      expect(state().items.every((i) => i.isBag && i.epc == null), isTrue);
      expect(state().total, closeTo(1.2 + 0.5 * 2, 1e-9));
    });

    test('removeBag drops the newest bag line of that type only', () {
      // The same catalog item scanned as a product is not a bag line.
      session.addProduct(_catalogBag);
      session.addBag(bags[0]);
      session.addBag(bags[1]);

      session.removeBag(_catalogBag.barcode);

      expect(state().bagCount, 1);
      expect(state().items.map((i) => (i.item.barcode, i.isBag)), [
        (_catalogBag.barcode, false),
        ('BAG-L', true),
      ]);

      session.removeBag(_catalogBag.barcode);
      expect(state().items, hasLength(2), reason: 'no bag line left to drop');
    });

    test('simulate-scan never adds a shopping bag', () {
      session.simulateScan();
      expect(state().items, isEmpty, reason: 'the only catalog item is a bag');
    });
  });
}
