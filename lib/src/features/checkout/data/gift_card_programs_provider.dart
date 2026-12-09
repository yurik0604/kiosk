import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../kiosk/data/kiosk_controller.dart';
import '../domain/gift_card_program.dart';

/// The gift-card programs this kiosk offers at checkout, in display order, as
/// switched on in the dashboard (`effective_payment_config.gift_cards`).
final giftCardProgramsProvider = Provider<List<GiftCardProgram>>((ref) {
  final ids = ref.watch(
    kioskControllerProvider.select(
      (s) => s.kiosk?.paymentConfig.giftCards ?? const <String>[],
    ),
  );
  return GiftCardProgram.fromWireIds(ids);
});
