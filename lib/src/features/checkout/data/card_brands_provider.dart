import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../kiosk/data/kiosk_controller.dart';
import '../domain/card_brand.dart';

/// The card brands whose logos this kiosk's card tile shows, in display order,
/// as chosen in the dashboard (`effective_payment_config.card_brands`); every
/// brand from a backend that predates the setting.
final cardBrandsProvider = Provider<List<CardBrand>>((ref) {
  final ids = ref.watch(
    kioskControllerProvider.select((s) => s.kiosk?.paymentConfig.cardBrands),
  );
  return ids == null ? CardBrand.values : CardBrand.fromWireIds(ids);
});
