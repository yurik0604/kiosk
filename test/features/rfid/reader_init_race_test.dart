import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader_controller.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader_registry.dart';
import 'package:kiosk/src/features/rfid/domain/antenna_settings.dart';
import 'package:kiosk/src/features/rfid/domain/cart_activation.dart';
import 'package:kiosk/src/features/rfid/domain/epc_word_rewrite.dart';
import 'package:kiosk/src/features/rfid/domain/reader_config.dart';
import 'package:kiosk/src/features/rfid/domain/reader_event.dart';
import 'package:kiosk/src/features/rfid/domain/reader_status.dart';
import 'package:kiosk/src/features/rfid/domain/reader_vendor.dart';
import 'package:kiosk/src/features/rfid/domain/tag_write_result.dart';

/// A reader whose connect, like the native one, returns at once: the result
/// arrives later as a status event ([finishConnect]).
class _FakeReader implements RfidReader {
  _FakeReader(this.id, this.log);
  final int id;
  final List<String> log;
  final _events = StreamController<ReaderEvent>.broadcast();

  void finishConnect() =>
      _events.add(const ReaderStatusEvent(status: ReaderStatus.connected));

  @override
  Future<void> connect(ReaderConfig config) async {
    log.add('reader$id.connect ${config.host}');
    _events.add(const ReaderStatusEvent(status: ReaderStatus.connecting));
  }

  @override
  Future<void> dispose() async => log.add('reader$id.dispose');

  @override
  Stream<ReaderEvent> get events => _events.stream;

  @override
  String get vendorId => 'fake';

  @override
  ReaderStatus get status => ReaderStatus.offline;

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> startInventory([CartActivation? activation]) async {}

  @override
  Future<void> stopInventory() async {}

  @override
  Future<List<TagWriteResult>> rewriteEpcWords(
    List<EpcWordRewrite> rewrites, {
    required Set<String> expected,
    int wordPointer = 2,
    Duration window = const Duration(seconds: 5),
  }) async => const [];

  @override
  Future<List<TagWriteResult>> writeEpcWord(
    List<String> epcs, {
    required String hexWord,
    int wordPointer = 2,
  }) async => const [];
}

class _FakeRegistry extends RfidReaderRegistry {
  _FakeRegistry(this.log);
  final List<String> log;
  final List<_FakeReader> made = [];

  @override
  RfidReader create(ReaderVendor vendor) {
    final reader = _FakeReader(made.length + 1, log);
    made.add(reader);
    return reader;
  }
}

ReaderConfig _config({String host = '192.168.68.60', double power = 18}) =>
    ReaderConfig(
      vendor: ReaderVendor.sensormaticIdx4000,
      host: host,
      antennas: {1: AntennaSettings(enabled: true, power: power)},
    );

void main() {
  late List<String> log;
  late _FakeRegistry registry;
  late ProviderContainer container;

  RfidReaderController reader() =>
      container.read(rfidReaderControllerProvider.notifier);

  setUp(() {
    log = [];
    registry = _FakeRegistry(log);
    container = ProviderContainer(
      overrides: [
        rfidReaderRegistryProvider.overrideWithValue(registry),
        readerConnectSettleTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 300),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  test('ReaderConfig has value equality', () {
    expect(_config(), _config());
    expect(_config().hashCode, _config().hashCode);
    expect(_config(power: 20), isNot(_config()));
    expect(_config(host: '10.0.0.1'), isNot(_config()));
  });

  test('cached then server boot with the same config connects once', () async {
    // Both boot applies start back to back, as KioskController does.
    final cached = reader().initFromServer(_config());
    final server = reader().initFromServer(_config());
    await Future.wait([cached, server]);

    expect(log, ['reader1.connect 192.168.68.60']);
    expect(registry.made, hasLength(1));
  });

  test('a changed config waits for the running connect to finish', () async {
    await reader().initFromServer(_config());
    expect(
      container.read(rfidReaderControllerProvider).status,
      ReaderStatus.connecting,
    );

    final second = reader().initFromServer(_config(power: 25));
    // Within the (300 ms) settle limit, the first reader is still setting up
    // and is left alone.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(log, ['reader1.connect 192.168.68.60']);

    registry.made.first.finishConnect();
    await second;

    expect(log, [
      'reader1.connect 192.168.68.60',
      'reader1.dispose',
      'reader2.connect 192.168.68.60',
    ]);
  });

  test('a connect that never settles is replaced after the timeout', () async {
    await reader().initFromServer(_config());

    // Settle limit shortened to 300 ms by the container override.
    await reader().applyConfig(_config(power: 25));

    expect(log.last, 'reader2.connect 192.168.68.60');
  });
}
