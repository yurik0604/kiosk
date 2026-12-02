import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../kiosk/data/kiosk_controller.dart';
import '../domain/sale_settings.dart';

/// The active kiosk's sales settings as published by the backend (none until a
/// kiosk is loaded). Drives the pre-flight item check, the tenders offered at
/// checkout, and whether checkout waits for an invoice number.
final saleSettingsProvider = Provider<SaleSettings>((ref) {
  return ref.watch(
        kioskControllerProvider.select((s) => s.kiosk?.saleSettings),
      ) ??
      SaleSettings.none;
});
