import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/logging/app_logger.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../kiosk/domain/kiosk_payment_config.dart';
import '../domain/payment_terminal.dart';
import 'simulated_payment_terminal.dart';
import 'synqpay/synqpay_pairing.dart';
import 'synqpay/synqpay_payment_terminal.dart';
import 'unavailable_payment_terminal.dart';

final _log = AppLogger.instance;

/// Builds the adapter for one terminal vendor from the kiosk's config. Throws
/// [PaymentSettingsMissing] when a setting it needs isn't there yet (the
/// selection is then `incomplete`).
typedef PaymentTerminalBuilder =
    PaymentTerminal Function(KioskPaymentConfig config);

/// The terminal adapters this app ships, by `effective_payment_config.vendor`
/// (the backend's `pos.payment_vendors`).
///
/// Adding a vendor: implement [PaymentTerminal] over its SDK, make it pass
/// `test/features/checkout/payment_terminal_conformance.dart`, register it
/// here, and add the same value to the backend's `PAYMENT_VENDORS`.
final Map<String, PaymentTerminalBuilder> paymentTerminalAdapters =
    Map.unmodifiable(<String, PaymentTerminalBuilder>{
      KioskPaymentConfig.simulatorVendor: (_) => SimulatedPaymentTerminal(),
      synqpayVendor: SynqpayPaymentTerminal.fromConfig,
    });

/// The backend's id of Synqpay (`pos.payment_vendors`).
const String synqpayVendor = 'synqpay';

/// Vendors with settings made on the kiosk itself ([localPaymentSettingsProvider]).
const Set<String> vendorsWithLocalSettings = {synqpayVendor};

enum PaymentTerminalSelectionStatus {
  /// The kiosk (and so its payment config) hasn't loaded yet.
  pending,

  /// A terminal adapter is configured and in use.
  ready,

  /// Card payment is turned off for this kiosk.
  disabled,

  /// The vendor's required settings aren't all set.
  incomplete,

  /// The configured vendor has no adapter in this build (or the simulator in a
  /// production build).
  unsupported,
}

/// Which terminal the kiosk uses, and why when there is none.
class PaymentTerminalSelection {
  const PaymentTerminalSelection._(this.status, this.vendor, this.terminal);

  /// A terminal in use — for injecting an adapter built elsewhere (tests,
  /// provider overrides).
  const PaymentTerminalSelection.ready(this.vendor, this.terminal)
    : status = PaymentTerminalSelectionStatus.ready;

  final PaymentTerminalSelectionStatus status;

  /// The configured vendor id ('' while pending).
  final String vendor;

  /// The terminal to charge through — an [UnavailablePaymentTerminal] unless
  /// [isAvailable].
  final PaymentTerminal terminal;

  /// The payment config is known (recovery may consult the terminal).
  bool get isResolved => status != PaymentTerminalSelectionStatus.pending;

  /// Card payment can be offered.
  bool get isAvailable => status == PaymentTerminalSelectionStatus.ready;

  /// Picks the adapter for [config]; null [config] means the kiosk isn't
  /// loaded. Never falls back to another vendor — an unknown one is refused.
  factory PaymentTerminalSelection.select(
    KioskPaymentConfig? config, {
    Map<String, PaymentTerminalBuilder>? adapters,
    bool allowSimulator = AppConfig.allowSimulatedPayments,
  }) {
    if (config == null) {
      return const PaymentTerminalSelection._(
        PaymentTerminalSelectionStatus.pending,
        '',
        UnavailablePaymentTerminal('kiosk not loaded'),
      );
    }
    final vendor = config.vendor;
    if (!config.enabled) {
      return PaymentTerminalSelection._(
        PaymentTerminalSelectionStatus.disabled,
        vendor,
        const UnavailablePaymentTerminal('card payment is turned off'),
      );
    }
    final builder = (adapters ?? paymentTerminalAdapters)[vendor];
    if (builder == null ||
        (vendor == KioskPaymentConfig.simulatorVendor && !allowSimulator)) {
      return PaymentTerminalSelection._(
        PaymentTerminalSelectionStatus.unsupported,
        vendor,
        UnavailablePaymentTerminal(
          builder == null
              ? 'no adapter for terminal vendor "$vendor"'
              : 'the simulated terminal is not allowed in this build',
        ),
      );
    }
    if (config.missing.isNotEmpty) {
      return PaymentTerminalSelection._(
        PaymentTerminalSelectionStatus.incomplete,
        vendor,
        UnavailablePaymentTerminal(
          'payment settings missing: ${config.missing.join(', ')}',
        ),
      );
    }
    final PaymentTerminal terminal;
    try {
      terminal = builder(config);
    } on PaymentSettingsMissing catch (e) {
      return PaymentTerminalSelection._(
        PaymentTerminalSelectionStatus.incomplete,
        vendor,
        UnavailablePaymentTerminal('$e'),
      );
    }
    return PaymentTerminalSelection._(
      PaymentTerminalSelectionStatus.ready,
      vendor,
      terminal,
    );
  }
}

/// Payment settings made on this kiosk rather than in the dashboard, by vendor
/// (laid over the backend's config): the API key from pairing with a Synqpay
/// terminal, when it was paired with the configured terminal.
final localPaymentSettingsProvider =
    FutureProvider<Map<String, Map<String, dynamic>>>((ref) async {
      final pairing = await ref.watch(synqpayPairingProvider.future);
      final serial = ref.watch(
        kioskControllerProvider.select(
          (s) => '${s.kiosk?.paymentConfig.config['serial_number'] ?? ''}',
        ),
      );
      return {
        if (pairing != null && pairing.isFor(serial))
          synqpayVendor: {'api_key': pairing.apiKey},
      };
    });

/// The kiosk's payment terminal for the vendor its payment config names,
/// rebuilt when that config (or the kiosk's own pairing) changes: the new
/// adapter is initialized (connects to its terminal) and the previous one
/// disposed. Pending until both the kiosk and the local settings have loaded.
final paymentTerminalSelectionProvider = Provider<PaymentTerminalSelection>((
  ref,
) {
  // Only the terminal's own settings: a change to what the checkout shows
  // (card brands, installments, …) must not reconnect the terminal.
  final config = ref.watch(
    kioskControllerProvider.select(
      (s) => s.kiosk?.paymentConfig.terminalSettings,
    ),
  );
  // Only a vendor with settings made on the kiosk waits for them to load.
  final local =
      config != null && vendorsWithLocalSettings.contains(config.vendor)
      ? ref.watch(localPaymentSettingsProvider)
      : null;
  final selection = PaymentTerminalSelection.select(
    local == null || local.hasValue || local.hasError
        ? config?.withLocalOverrides(local?.value?[config.vendor])
        : null,
  );
  if (selection.isResolved) {
    final log = selection.isAvailable ? _log.i : _log.w;
    log(
      'Payment terminal: ${selection.status.name} '
      '(vendor "${selection.vendor}")'
      '${switch (selection.terminal) {
        UnavailablePaymentTerminal(:final reason) => ' — card payment unavailable: $reason',
        _ => '',
      }}',
    );
  }
  if (selection.isAvailable) unawaited(selection.terminal.initialize());
  ref.onDispose(selection.terminal.dispose);
  return selection;
});

/// The terminal in use. Read it per operation (it changes with the config).
final paymentTerminalProvider = Provider<PaymentTerminal>(
  (ref) => ref.watch(paymentTerminalSelectionProvider).terminal,
);

/// Whether the checkout may offer card payment.
final cardPaymentAvailableProvider = Provider<bool>(
  (ref) => ref.watch(paymentTerminalSelectionProvider).isAvailable,
);
