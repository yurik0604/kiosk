import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../objectbox.g.dart';
import '../../../core/database/object_box.dart';
import '../domain/catalog_item.dart';

final objectBoxProvider = Provider<ObjectBox>((ref) {
  throw UnimplementedError('ObjectBox must be initialized in main()');
});

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return CatalogRepository(ref.watch(objectBoxProvider));
});

class CatalogRepository {
  CatalogRepository(this._box);

  final ObjectBox _box;

  CatalogItem? findByBarcode(String barcode) {
    final query =
        _box.catalogItems.query(CatalogItem_.barcode.equals(barcode)).build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  /// The item whose main barcode is [barcode], else one listing it as an
  /// alternate barcode (`barcode_1`…`barcode_3`), or null.
  CatalogItem? findByAnyBarcode(String barcode) {
    final exact = findByBarcode(barcode);
    if (exact != null) return exact;
    final query = _box.catalogItems
        .query(
          CatalogItem_.barcode1
              .equals(barcode)
              .or(CatalogItem_.barcode2.equals(barcode))
              .or(CatalogItem_.barcode3.equals(barcode)),
        )
        .build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  List<CatalogItem> all() => _box.catalogItems.getAll();

  /// Picks a random product for the simulate-scan action, leaving out the
  /// [exclude]d barcodes (the kiosk's shopping bags: a shopper chooses those
  /// in the bag picker, a simulated tag scan never adds one). All catalog items
  /// are treated as available (the catalog carries no stock quantity).
  CatalogItem? randomAvailable({Set<String> exclude = const {}}) {
    final list = all().where((p) => !exclude.contains(p.barcode)).toList();
    if (list.isEmpty) return null;
    list.shuffle();
    return list.first;
  }
}
