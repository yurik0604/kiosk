import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/auth/data/secure_storage.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_client.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_pairing.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_transport.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';

import 'fake_synqpay_device.dart';

class _MemoryStorage implements SecureStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

void main() {
  const terminal = SynqpayEndpoint(host: '192.168.68.57', port: 8443);
  const serial = '246VKR541247';

  late FakeSynqpayDevice device;
  late _MemoryStorage storage;
  late ProviderContainer container;

  setUp(() {
    device = FakeSynqpayDevice()..serialNumber = serial;
    storage = _MemoryStorage();
    container = ProviderContainer(
      overrides: [
        synqpayStorageProvider.overrideWithValue(storage),
        synqpayClientProvider.overrideWithValue(SynqpayClient(device)),
      ],
    );
  });
  tearDown(() => container.dispose());

  SynqpayPairingController controller() =>
      container.read(synqpayPairingProvider.notifier);

  test('pair → code → authenticate stores the key for this terminal', () async {
    expect(await container.read(synqpayPairingProvider.future), isNull);

    await controller().requestCode(terminal: terminal, serialNumber: serial);
    // Pairing goes without a key; the terminal now shows the code.
    expect(device.endpoint!.apiKey, isEmpty);
    expect(device.methods, ['pair']);

    final pairing = await controller().confirmCode(
      host: terminal.host,
      serialNumber: serial,
      code: device.otp,
    );

    expect(pairing.apiKey, device.issuedKey);
    expect(storage.values[SynqpayPairingController.storageKey], isNotNull);
    expect(container.read(synqpayPairingProvider).value?.apiKey, '1234abcd');

    // The key turns card payment on for the dashboard's Synqpay config.
    final config = const KioskPaymentConfig(
      vendor: synqpayVendor,
      config: {'host': '192.168.68.57', 'port': 8443, 'serial_number': serial},
    ).withLocalOverrides({'api_key': pairing.apiKey});
    expect(
      PaymentTerminalSelection.select(config).status,
      PaymentTerminalSelectionStatus.ready,
    );
  });

  test('a wrong serial number is refused before any code is shown', () async {
    await expectLater(
      controller().requestCode(terminal: terminal, serialNumber: 'WRONG'),
      throwsA(
        isA<SynqpayRpcException>().having(
          (e) => e.code,
          'code',
          SynqpayErrorCode.invalidParam,
        ),
      ),
    );
  });

  test('a wrong code stores nothing', () async {
    await controller().requestCode(terminal: terminal, serialNumber: serial);

    await expectLater(
      controller().confirmCode(
        host: terminal.host,
        serialNumber: serial,
        code: '000000',
      ),
      throwsA(isA<SynqpayRpcException>()),
    );
    expect(storage.values, isEmpty);
  });

  test('the stored pairing survives a restart', () async {
    await controller().requestCode(terminal: terminal, serialNumber: serial);
    await controller().confirmCode(
      host: terminal.host,
      serialNumber: serial,
      code: device.otp,
    );

    final restarted = ProviderContainer(
      overrides: [synqpayStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(restarted.dispose);
    final loaded = await restarted.read(synqpayPairingProvider.future);
    expect(loaded?.apiKey, '1234abcd');
    expect(loaded?.serialNumber, serial);
  });
}
