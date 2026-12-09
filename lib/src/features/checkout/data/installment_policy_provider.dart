import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../kiosk/data/kiosk_controller.dart';
import '../domain/payment_plan.dart';
import 'payment_terminal_registry.dart';

/// How this kiosk may split a card payment, as set in the dashboard
/// (`effective_payment_config.installments`) — [InstallmentPolicy.off] when the
/// terminal in use can't split a charge, or from a backend that predates it.
final installmentPolicyProvider = Provider<InstallmentPolicy>((ref) {
  final canSplit = ref.watch(
    paymentTerminalProvider.select((t) => t.capabilities.canSplitPayments),
  );
  if (!canSplit) return InstallmentPolicy.off;
  return ref.watch(
        kioskControllerProvider.select(
          (s) => s.kiosk?.paymentConfig.installments,
        ),
      ) ??
      InstallmentPolicy.off;
});
