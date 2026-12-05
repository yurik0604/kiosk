import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/data/catalog_sync_controller.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../kiosk/domain/kiosk.dart';
import '../../kiosk/domain/kiosk_catalog_config.dart';
import '../domain/shopping_bag.dart';

final _log = AppLogger.instance;

/// The shopping bags this kiosk offers (its group's, or its own override —
/// see [Kiosk.bags]), resolved against the local catalog. Empty when bags are
/// switched off or none is configured — the "Need a bag?" tile and prompts
/// are then hidden.
///
/// Recomputed when the kiosk's settings change and after each catalog sync,
/// so a catalog bag appears as soon as the catalog that holds it arrives.
final shoppingBagsProvider = Provider<List<ShoppingBag>>((ref) {
  final config = ref.watch(
    kioskControllerProvider.select(
      (s) => s.kiosk?.bags ?? KioskBagsConfig.none,
    ),
  );
  if (config.offered.isEmpty) return const [];

  ref.watch(
    catalogSyncControllerProvider.select(
      (s) => (s.localSyncDate, s.totalItems),
    ),
  );
  final catalog = ref.watch(catalogRepositoryProvider);
  return ShoppingBag.resolve(
    config.offered,
    findInCatalog: catalog.findByAnyBarcode,
    onMissing: (bag) => _log.w(
      'Shopping bag ${bag.barcode} is not in the local catalog; not offered',
    ),
  );
});

/// Barcodes of the offered bags: a bag goes into the cart only through the
/// bag picker, never from a tag read or a simulated scan.
final shoppingBagBarcodesProvider = Provider<Set<String>>(
  (ref) => {for (final bag in ref.watch(shoppingBagsProvider)) bag.barcode},
);
