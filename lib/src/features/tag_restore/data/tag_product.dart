import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_item.dart';
import '../../rfid/data/tag_processing/tag_processing_coordinator.dart';
import '../../rfid/domain/rfid_tag.dart';

final _log = AppLogger.instance;

/// The catalog product a tag's EPC stands for, found the way the cart finds
/// it: the EPC goes through the cart's tag-processing pipeline
/// ([TagProcessingCoordinator.decodeTags] — barcode decode under the group's
/// encoding standard, then the group filter) and the decoded barcode is looked
/// up in the local catalog. Null when the EPC doesn't decode, the group filter
/// drops it, or the catalog has no such product.
///
/// Pass the tag's own EPC, without the sold mark: the mark replaces the bits
/// the barcode is decoded from.
final tagProductProvider = FutureProvider.autoDispose
    .family<CatalogItem?, String>((ref, epc) async {
      final tags = await ref
          .read(tagProcessingCoordinatorProvider.notifier)
          .decodeTags([RfidTag(epc: epc, readTime: DateTime.now())]);
      if (tags.isEmpty) {
        _log.i('Tag product: $epc does not decode for this group');
        return null;
      }
      final barcode = tags.first.barcode;
      final item = ref.read(catalogRepositoryProvider).findByBarcode(barcode);
      if (item == null) {
        _log.i('Tag product: $epc → barcode "$barcode" is not in the catalog');
      }
      return item;
    });
