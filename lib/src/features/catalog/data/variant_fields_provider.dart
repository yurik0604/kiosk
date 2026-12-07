import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../kiosk/data/kiosk_controller.dart';
import '../domain/variant_fields.dart';

/// Which catalog `attrs` keys hold an item's colour and size, as the active
/// kiosk publishes them (`variant_fields`; none until a kiosk is loaded, or
/// from an older backend: then no colour / size is shown). Restored with the
/// cached kiosk when offline.
final variantFieldsProvider = Provider<VariantFields>((ref) {
  return ref.watch(
        kioskControllerProvider.select((s) => s.kiosk?.variantFields),
      ) ??
      VariantFields.none;
});
