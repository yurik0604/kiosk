import 'package:flutter/foundation.dart';

/// The payment software this kiosk uses, as the backend resolved it
/// (`effective_payment_config`: the group's default with the kiosk's overrides).
///
/// [vendor] selects the terminal adapter built into the app (one per payment
/// software); [config] holds that vendor's settings, whose names the backend
/// defines (`GET v1/kiosks/payment-vendors/`). [config] may hold secrets (an
/// API key): the kiosk keeps it in secure storage and never logs it.
///
/// [giftCards] lists the gift-card programs whose tiles the checkout shows
/// (wire ids, e.g. `dreamcard`); it is independent of [enabled], which is about
/// the card terminal only.
///
/// A backend that predates the setting sends nothing: that keeps the simulator,
/// which is what every kiosk used before (a `prod` build refuses it).
class KioskPaymentConfig {
  const KioskPaymentConfig({
    this.enabled = true,
    this.vendor = simulatorVendor,
    this.config = const {},
    this.missing = const [],
    this.giftCards = const [],
  });

  /// The backend's id of the simulated terminal.
  static const String simulatorVendor = 'simulator';

  /// False turns card payment off on this kiosk.
  final bool enabled;

  /// Wire id of the payment software, e.g. `simulator`; '' when none is chosen.
  final String vendor;

  /// The vendor's settings, defaults included.
  final Map<String, dynamic> config;

  /// Required settings without a value: card payment stays off until none.
  final List<String> missing;

  /// Wire ids of the gift-card programs offered at checkout, in the backend's
  /// order; empty when none (or from a backend that predates them).
  final List<String> giftCards;

  factory KioskPaymentConfig.fromJson(Map<String, dynamic> json) {
    if (json.isEmpty) return const KioskPaymentConfig();
    final config = json['config'];
    final missing = json['missing'];
    final giftCards = json['gift_cards'];
    return KioskPaymentConfig(
      enabled: json['enabled'] == true,
      vendor: json['vendor'] as String? ?? '',
      config: config is Map<String, dynamic> ? config : const {},
      missing: missing is List
          ? missing.map((name) => '$name').toList(growable: false)
          : const [],
      giftCards: giftCards is List
          ? giftCards.whereType<String>().toList(growable: false)
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'vendor': vendor,
    'config': config,
    'missing': missing,
    'gift_cards': giftCards,
  };

  @override
  bool operator ==(Object other) =>
      other is KioskPaymentConfig &&
      other.enabled == enabled &&
      other.vendor == vendor &&
      mapEquals(other.config, config) &&
      listEquals(other.missing, missing) &&
      listEquals(other.giftCards, giftCards);

  @override
  int get hashCode => Object.hash(
    enabled,
    vendor,
    Object.hashAllUnordered(
      config.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(missing),
    Object.hashAll(giftCards),
  );

  /// Setting names only — never their values.
  @override
  String toString() =>
      'KioskPaymentConfig{vendor: $vendor, enabled: $enabled, '
      'settings: ${config.keys.join(',')}, missing: ${missing.join(',')}, '
      'gift cards: ${giftCards.join(',')}}';
}
