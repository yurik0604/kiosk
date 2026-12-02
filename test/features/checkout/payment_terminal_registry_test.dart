import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/simulated_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/data/unavailable_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_transaction.dart';
import 'package:kiosk/src/features/kiosk/data/kiosk_controller.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_rfid_config.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_state.dart';

/// Kiosk state under the test's control (no backend, no storage).
class _FakeKioskController extends KioskController {
  _FakeKioskController(this._initial);
  final KioskStateData _initial;

  @override
  KioskStateData build() => _initial;

  void set(KioskStateData next) => state = next;
}

Kiosk _kiosk(KioskPaymentConfig payment) => Kiosk(
  id: 1,
  name: 'k',
  slug: 'k',
  description: '',
  accessCode: '5555',
  catalogConfig: const {},
  rfidConfig: KioskRfidConfig.fromJson(const {}),
  paymentConfig: payment,
);

void main() {
  group('PaymentTerminalSelection.select', () {
    test('no kiosk yet → pending, nothing charged', () {
      final s = PaymentTerminalSelection.select(null);
      expect(s.status, PaymentTerminalSelectionStatus.pending);
      expect(s.isResolved, isFalse);
      expect(s.isAvailable, isFalse);
      expect(s.terminal, isA<UnavailablePaymentTerminal>());
    });

    test('the simulator when allowed', () {
      final s = PaymentTerminalSelection.select(
        const KioskPaymentConfig(),
        allowSimulator: true,
      );
      expect(s.status, PaymentTerminalSelectionStatus.ready);
      expect(s.terminal, isA<SimulatedPaymentTerminal>());
    });

    test('the simulator refused in a production build', () {
      final s = PaymentTerminalSelection.select(
        const KioskPaymentConfig(),
        allowSimulator: false,
      );
      expect(s.status, PaymentTerminalSelectionStatus.unsupported);
      expect(s.isResolved, isTrue);
      expect(s.terminal, isA<UnavailablePaymentTerminal>());
    });

    test('turned off → disabled', () {
      final s = PaymentTerminalSelection.select(
        const KioskPaymentConfig(enabled: false),
        allowSimulator: true,
      );
      expect(s.status, PaymentTerminalSelectionStatus.disabled);
      expect(s.isAvailable, isFalse);
    });

    test('an unknown vendor is refused, never replaced by another', () {
      final s = PaymentTerminalSelection.select(
        const KioskPaymentConfig(vendor: 'acme-pay'),
        allowSimulator: true,
      );
      expect(s.status, PaymentTerminalSelectionStatus.unsupported);
      expect(s.vendor, 'acme-pay');
      expect(
        (s.terminal as UnavailablePaymentTerminal).reason,
        contains('acme-pay'),
      );
    });

    test('a registered adapter gets the kiosk config', () {
      KioskPaymentConfig? seen;
      final s = PaymentTerminalSelection.select(
        const KioskPaymentConfig(
          vendor: 'acme-pay',
          config: {'host': '10.0.0.9', 'port': 8443},
        ),
        adapters: {
          'acme-pay': (config) {
            seen = config;
            return const UnavailablePaymentTerminal('stand-in');
          },
        },
      );
      expect(s.isAvailable, isTrue);
      expect(seen?.config, {'host': '10.0.0.9', 'port': 8443});
    });

    test('a vendor with settings missing is not used', () {
      final s = PaymentTerminalSelection.select(
        const KioskPaymentConfig(vendor: 'acme-pay', missing: ['host']),
        adapters: {
          'acme-pay': (_) => fail('must not build the adapter'),
        },
      );
      expect(s.status, PaymentTerminalSelectionStatus.incomplete);
      expect(s.isAvailable, isFalse);
      expect(
        (s.terminal as UnavailablePaymentTerminal).reason,
        contains('host'),
      );
    });

    test('no payment software chosen → card payment off', () {
      final s = PaymentTerminalSelection.select(
        KioskPaymentConfig.fromJson(const {
          'enabled': false,
          'vendor': '',
          'source': 'group',
          'config': <String, dynamic>{},
          'origins': <String, dynamic>{},
          'missing': <String>[],
        }),
        allowSimulator: true,
      );
      expect(s.isAvailable, isFalse);
    });
  });

  test(
    'the unavailable terminal declines at once, with nothing charged',
    () async {
      final events = await const UnavailablePaymentTerminal(
        'off',
      ).charge(10, reference: 'r').toList();
      expect(events.single.status, PaymentTransactionStatus.error);
      expect(events.single.message, contains('off'));
      expect(
        const UnavailablePaymentTerminal('off').capabilities,
        same(TerminalCapabilities.none),
      );
    },
  );

  group('providers follow the kiosk payment config', () {
    late _FakeKioskController kiosk;
    late ProviderContainer container;

    setUp(() {
      kiosk = _FakeKioskController(const KioskStateData.unknown());
      container = ProviderContainer(
        overrides: [kioskControllerProvider.overrideWith(() => kiosk)],
      );
      container.read(kioskControllerProvider); // initialise the fake
    });
    tearDown(() => container.dispose());

    test('pending until the kiosk loads, then the configured terminal', () {
      expect(container.read(cardPaymentAvailableProvider), isFalse);
      expect(
        container.read(paymentTerminalSelectionProvider).isResolved,
        isFalse,
      );

      kiosk.set(KioskStateData.ready(_kiosk(const KioskPaymentConfig())));
      // Tests run in the `local` flavour, where the simulator is allowed.
      expect(container.read(cardPaymentAvailableProvider), isTrue);
      expect(
        container.read(paymentTerminalProvider),
        isA<SimulatedPaymentTerminal>(),
      );

      kiosk.set(
        KioskStateData.ready(_kiosk(const KioskPaymentConfig(enabled: false))),
      );
      expect(container.read(cardPaymentAvailableProvider), isFalse);
      expect(
        container.read(paymentTerminalProvider),
        isA<UnavailablePaymentTerminal>(),
      );
    });

    test('an unchanged config keeps the same terminal instance', () {
      kiosk.set(KioskStateData.ready(_kiosk(const KioskPaymentConfig())));
      final first = container.read(paymentTerminalProvider);
      // A resync that returns an equal config must not rebuild (or cancel)
      // the terminal mid-checkout.
      kiosk.set(KioskStateData.ready(_kiosk(const KioskPaymentConfig())));
      expect(container.read(paymentTerminalProvider), same(first));
    });
  });

  test('Kiosk round-trips effective_payment_config; absent = simulator', () {
    final json = {
      'id': 3,
      'name': 'k',
      'slug': 'k',
      // The kiosk's own layer: never used, the backend resolved it already.
      'payment_config': {'enabled': null, 'vendor': '', 'config': {}},
      'effective_payment_config': {
        'enabled': true,
        'vendor': 'acme-pay',
        'source': 'group',
        'config': {'host': '10.0.0.9', 'port': 8443, 'api_key': 's3cret'},
        'origins': {'host': 'kiosk'},
        'missing': <String>[],
      },
    };
    final k = Kiosk.fromJson(json);
    expect(k.paymentConfig.vendor, 'acme-pay');
    expect(k.paymentConfig.config['port'], 8443);
    expect(k.paymentConfig.enabled, isTrue);
    expect(Kiosk.fromJson(k.toJson()), k);
    expect(
      Kiosk.fromJson({'id': 3, 'name': 'k', 'slug': 'k'}).paymentConfig,
      const KioskPaymentConfig(),
    );
    expect(
      k.paymentConfig.toString(),
      isNot(contains('s3cret')),
      reason: 'secrets are never printed',
    );
  });
}
