import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/logging/app_logger.dart';
import '../../../auth/data/secure_storage.dart';
import 'synqpay_client.dart';
import 'synqpay_payment_terminal.dart';
import 'synqpay_transport.dart';

final _log = AppLogger.instance;

/// The API key this kiosk got by pairing with a Synqpay terminal, and which
/// terminal it belongs to.
class SynqpayPairing {
  const SynqpayPairing({
    required this.apiKey,
    required this.serialNumber,
    required this.host,
    required this.pairedAt,
  });

  final String apiKey;
  final String serialNumber;
  final String host;
  final DateTime pairedAt;

  /// Whether this pairing is for the terminal with [serial] (an unset serial on
  /// either side can't tell them apart, so it matches).
  bool isFor(String serial) =>
      serial.isEmpty || serialNumber.isEmpty || serial == serialNumber;

  Map<String, dynamic> toJson() => {
    'api_key': apiKey,
    'serial_number': serialNumber,
    'host': host,
    'paired_at': pairedAt.toIso8601String(),
  };

  static SynqpayPairing? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['api_key'];
    if (key is! String || key.isEmpty) return null;
    return SynqpayPairing(
      apiKey: key,
      serialNumber: '${json['serial_number'] ?? ''}',
      host: '${json['host'] ?? ''}',
      pairedAt:
          DateTime.tryParse('${json['paired_at'] ?? ''}') ?? DateTime.now(),
    );
  }

  /// Never prints the key.
  @override
  String toString() =>
      'SynqpayPairing(serial: $serialNumber, host: $host, at: $pairedAt)';
}

/// The kiosk's Synqpay pairing (null when not paired), kept in secure storage.
///
/// Pairing (docs.synqpay.com/getting-started/pairing): [requestCode] sends
/// `pair` with the terminal's serial number and the terminal shows a 6-digit
/// code for 30 seconds; [confirmCode] sends it with `authenticate` and stores
/// the API key the terminal returns. Card payment turns on with it (see
/// `localPaymentSettingsProvider`).
class SynqpayPairingController extends AsyncNotifier<SynqpayPairing?> {
  static const storageKey = 'synqpay.pairing';

  SecureStorage get _storage => ref.read(synqpayStorageProvider);
  SynqpayClient get _client => ref.read(synqpayClientProvider);

  @override
  Future<SynqpayPairing?> build() async {
    final raw = await _storage.read(storageKey);
    if (raw == null) return null;
    try {
      return SynqpayPairing.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Asks the [terminal] to show a pairing code. Throws
  /// [SynqpayRpcException] (e.g. wrong serial number, terminal busy) or
  /// [SynqpayNotSentException] (unreachable).
  Future<void> requestCode({
    required SynqpayEndpoint terminal,
    required String serialNumber,
  }) async {
    await _client.connect(terminal.withApiKey(''));
    await _client.call('pair', params: {'serialNumber': serialNumber});
    _log.i(
      'Synqpay: pairing code requested from ${terminal.describe} '
      '($serialNumber)',
    );
  }

  /// Completes pairing with the [code] shown on the terminal and stores the
  /// key. Throws [SynqpayRpcException] when the code is wrong or expired.
  Future<SynqpayPairing> confirmCode({
    required String host,
    required String serialNumber,
    required String code,
  }) async {
    final result = await _client.call('authenticate', params: {'otp': code});
    final key = result?['apiKey'];
    if (key is! String || key.isEmpty) {
      throw const SynqpayRpcException(
        SynqpayErrorCode.general,
        'the terminal returned no API key',
      );
    }
    final pairing = SynqpayPairing(
      apiKey: key,
      serialNumber: serialNumber,
      host: host,
      pairedAt: DateTime.now(),
    );
    await _storage.write(storageKey, jsonEncode(pairing.toJson()));
    _log.i('Synqpay: paired with $pairing');
    state = AsyncData(pairing);
    return pairing;
  }

  /// Forgets the key (the dashboard's API key, if any, applies again).
  Future<void> forget() async {
    await _storage.delete(storageKey);
    _log.i('Synqpay: pairing forgotten');
    state = const AsyncData(null);
  }
}

final synqpayStorageProvider = Provider<SecureStorage>((_) => SecureStorage());

/// The shared link to the terminal (one client connection at a time).
final synqpayClientProvider = Provider<SynqpayClient>(
  (_) => synqpaySharedClient,
);

final synqpayPairingProvider =
    AsyncNotifierProvider<SynqpayPairingController, SynqpayPairing?>(
      SynqpayPairingController.new,
    );
