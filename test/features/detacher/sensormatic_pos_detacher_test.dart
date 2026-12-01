import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk/src/features/detacher/data/sensormatic_pos_detacher.dart';
import 'package:kiosk/src/features/detacher/domain/detacher.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_config.dart';

/// The on-reader POS app, as observed on an IDX-4000 (app V0.99): error bodies
/// carry an `Error 400: Bad Request` status line before the JSON, EPCs come back
/// lower-cased, and a start while another LLRP client holds the reader fails
/// with `rc=-5`. `/posconfig` only takes a complete config (passwords
/// included) and never returns the passwords.
class _FakePosApp {
  /// The reader's POS config (as `GET /posconfig` returns it).
  Map<String, dynamic> posconfig = {
    'ID': '11111111',
    'HardTagMask': 'B0',
    'HardTagMaskBits': 0,
    'HardTagMaskPointer': 36,
    'SoldBits': 16,
    'SoldBitsPointer': 0,
    'MinRssiThresh': 24,
    'TagDetachingDwellTimeMS': 3500,
    'mode': 'detachingonly',
  };

  /// Bodies written to `POST /posconfig`.
  final List<Map<String, dynamic>> configWrites = [];

  /// Starts that fail because the kiosk still holds the reader.
  int busyStarts = 0;

  /// Status the app reports per (lower-case) EPC; unlisted EPCs → Detachable.
  final Map<String, String> statuses = {};

  List<String> passbys = const [];

  bool open = false;
  List<String> list = const [];
  final List<String> calls = [];
  final List<Map<String, dynamic>> bodies = [];

  late final client = MockClient((request) async {
    calls.add('${request.method} ${request.url.path}');
    if (request.body.isNotEmpty) {
      bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
    }
    switch ('${request.method} ${request.url.path}') {
      case 'GET /posconfig':
        return http.Response(jsonEncode(posconfig), 200);
      case 'POST /posconfig':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (!body.containsKey('password')) {
          return _error('{"RunTimeError":"Password settings are invalid"}');
        }
        configWrites.add(body);
        posconfig = {
          for (final key in posconfig.keys) key: body[key] ?? posconfig[key],
        };
        return http.Response('', 204);
      case 'POST /transaction':
        if (busyStarts > 0) {
          busyStarts--;
          return _error(
            '{"RunTimeError":["[prepare.430] ERROR: '
            'checkConnectionStatus() failed, rc=-5"]}',
          );
        }
        open = true;
        return http.Response('', 204);
      case 'POST /transaction/detach-list':
        list = [
          for (final e in (jsonDecode(request.body)['Products'] as List))
            (e as String).toLowerCase(),
        ];
        open = true; // the beta app opens one implicitly
        return http.Response('', 204);
      case 'GET /transaction':
        return open ? _transaction() : _noTransaction();
      case 'DELETE /transaction':
        if (!open) return _noTransaction();
        open = false;
        return _transaction();
    }
    return http.Response('', 404);
  });

  http.Response _transaction() => http.Response(
    jsonEncode({
      'Id': 'r1',
      'PosStage': 'Detaching',
      'Products': [
        for (final epc in list)
          {
            'Epc': epc,
            'Status': statuses[epc] ?? 'Detachable',
            'Retries': epc.endsWith('2') ? '1' : 0,
            'Confirmed': true,
          },
      ],
      'Passbys': passbys,
    }),
    200,
  );

  static http.Response _noTransaction() =>
      _error('{"RunTimeError":"Active transaction not found"}');

  static http.Response _error(String json) =>
      http.Response('Error 400: Bad Request\n$json', 400);
}

void main() {
  late _FakePosApp app;
  late SensormaticPosDetacher detacher;

  const epcs = ['E2000000000000000000AAA1', 'E2000000000000000000AAA2'];

  setUp(() {
    app = _FakePosApp();
    detacher = SensormaticPosDetacher(
      host: '192.168.68.60',
      posId: 'kiosk5',
      client: app.client,
      busyRetryDelay: Duration.zero,
    );
  });

  test(
    'open starts a DetachingOnly transaction, sends the list, then reads it',
    () async {
      final snapshot = await detacher.open(reference: 'R-1001', epcs: epcs);

      expect(app.calls, [
        'GET /posconfig',
        'POST /transaction',
        'POST /transaction/detach-list',
        'GET /transaction',
      ]);
      // The reader already uses the default sold mark: nothing is written.
      expect(app.configWrites, isEmpty);
      expect(app.bodies.first, {
        'Id': 'R-1001',
        'PosId': 'kiosk5',
        'Mode': 'DetachingOnly',
      });
      expect(app.bodies[1], {'Products': epcs});
      // Reported in the order sent, with the EPCs as sent (not lower-cased).
      expect(snapshot.items.map((i) => i.epc), epcs);
      expect(
        snapshot.items.map((i) => i.status),
        everyElement(DetachItemStatus.waiting),
      );
      expect(snapshot.isComplete, isFalse);
    },
  );

  test('a start while the kiosk still holds the reader is retried', () async {
    app.busyStarts = 2;
    await detacher.open(reference: 'R-1', epcs: epcs);
    expect(app.calls.where((c) => c == 'POST /transaction'), hasLength(3));
  });

  test('gives up once the reader stays held', () async {
    app.busyStarts = 99;
    await expectLater(
      detacher.open(reference: 'R-1', epcs: epcs),
      throwsA(
        isA<DetacherException>().having(
          (e) => e.readerBusy,
          'readerBusy',
          true,
        ),
      ),
    );
    expect(app.calls.where((c) => c == 'POST /transaction'), hasLength(5));
    expect(app.calls, isNot(contains('POST /transaction/detach-list')));
  });

  test('maps every POS status', () async {
    await detacher.open(
      reference: 'R-1',
      epcs: const ['A1', 'A2', 'A3', 'A4', 'A5'],
    );
    app.statuses.addAll({
      'a1': 'Detached',
      'a2': 'Detached-Flip-Error',
      'a3': 'Detached-Error',
      'a4': 'Unknown',
      'a5': 'Detachable',
    });
    app.passbys = const ['30340000000000000000BEEF'];

    final snapshot = await detacher.poll();
    expect(snapshot.items.map((i) => i.status), [
      DetachItemStatus.detached,
      DetachItemStatus.detachedUnmarked,
      DetachItemStatus.failed,
      DetachItemStatus.notDetachable,
      DetachItemStatus.waiting,
    ]);
    expect(snapshot.items[1].retries, 1); // sent as the string "1"
    expect(snapshot.unexpected, ['30340000000000000000BEEF']);
  });

  test('complete once every tag is released or not a hard tag', () async {
    await detacher.open(reference: 'R-1', epcs: epcs);
    app.statuses.addAll({
      epcs[0].toLowerCase(): 'Detached',
      epcs[1].toLowerCase(): 'Unknown',
    });
    final snapshot = await detacher.poll();
    expect(snapshot.isComplete, isTrue);
    expect(snapshot.hasNothingToDetach, isFalse);
  });

  test('close ends the transaction and returns its summary', () async {
    await detacher.open(reference: 'R-1', epcs: epcs);
    app.statuses[epcs[0].toLowerCase()] = 'Detached';

    final summary = await detacher.close();
    expect(app.open, isFalse);
    expect(summary.items.first.status, DetachItemStatus.detached);
  });

  test(
    'closing a session that is already gone returns the last state',
    () async {
      await detacher.open(reference: 'R-1', epcs: epcs);
      app.open = false;
      final summary = await detacher.close();
      expect(summary.items.map((i) => i.epc), epcs);
    },
  );

  test('a lost session surfaces as an error on poll', () async {
    await detacher.open(reference: 'R-1', epcs: epcs);
    app.open = false;
    await expectLater(detacher.poll(), throwsA(isA<DetacherException>()));
  });

  test('abandon ends a stale session and never throws', () async {
    app.open = true;
    await detacher.abandon();
    expect(app.open, isFalse);

    // Nothing open, then an unreachable reader: still quiet.
    await detacher.abandon();
    final down = SensormaticPosDetacher(
      host: '192.168.68.60',
      posId: 'k',
      client: MockClient((_) async => throw http.ClientException('refused')),
    );
    await down.abandon();
  });

  test('an unreachable reader is a DetacherException', () async {
    final down = SensormaticPosDetacher(
      host: '192.168.68.60',
      posId: 'k',
      client: MockClient((_) async => throw http.ClientException('refused')),
    );
    await expectLater(
      down.open(reference: 'R-1', epcs: epcs),
      throwsA(
        isA<DetacherException>()
            .having((e) => e.readerBusy, 'readerBusy', false)
            .having((e) => e.unreachable, 'unreachable', true),
      ),
    );
  });

  test('warm-up opens and ends an empty session', () async {
    expect(await detacher.warmUp(), DetacherWarmUp.ready);
    expect(app.calls, [
      'GET /posconfig',
      'POST /transaction',
      'DELETE /transaction',
    ]);
    expect(app.bodies.single['Id'], 'kiosk-warm-up');
    expect(app.open, isFalse);
  });

  test('warm-up sets the sold mark, so the first sale only reads it', () async {
    final filterBit = SensormaticPosDetacher(
      host: '192.168.68.60',
      posId: 'kiosk5',
      soldMark: DetacherSoldMark.filterBit,
      client: app.client,
    );
    expect(await filterBit.warmUp(), DetacherWarmUp.ready);
    expect(app.configWrites, hasLength(1));

    app.calls.clear();
    await filterBit.open(reference: 'R-1', epcs: epcs);
    expect(app.calls, isNot(contains('POST /posconfig')));
  });

  test('a failed warm-up never throws and leaves nothing open', () async {
    app.busyStarts = 99;
    expect(await detacher.warmUp(), DetacherWarmUp.failed);
    expect(app.open, isFalse);
  });

  test('an unreachable reader warms up as unreachable', () async {
    final down = SensormaticPosDetacher(
      host: '192.168.68.60',
      posId: 'k',
      client: MockClient(
        (_) async => throw http.ClientException('No route to host'),
      ),
    );
    expect(await down.warmUp(), DetacherWarmUp.unreachable);
  });

  test('the settle time follows the reader dwell time', () async {
    app.posconfig['TagDetachingDwellTimeMS'] = 2000;
    await detacher.open(reference: 'R-1', epcs: epcs);
    expect(detacher.settleAfterRelease, const Duration(milliseconds: 3500));
  });

  group('sold mark', () {
    test('the filter bit is set on the reader before the session', () async {
      final filterBit = SensormaticPosDetacher(
        host: '192.168.68.60',
        posId: 'kiosk5',
        soldMark: DetacherSoldMark.filterBit,
        client: app.client,
      );
      await filterBit.open(reference: 'R-1', epcs: epcs);

      expect(app.calls.take(3), [
        'GET /posconfig',
        'POST /posconfig',
        'POST /transaction',
      ]);
      final write = app.configWrites.single;
      expect(write['SoldBits'], 1);
      expect(write['SoldBitsPointer'], 10);
      // The rest of the reader's config is sent back unchanged, with the
      // password block the reader requires.
      expect(write['HardTagMaskPointer'], 36);
      expect(write['mode'], 'detachingonly');
      expect(write['password'], isEmpty);
      expect(app.posconfig['SoldBits'], 1);
    });

    test('is not rewritten once the reader matches', () async {
      app.posconfig['SoldBits'] = 1;
      app.posconfig['SoldBitsPointer'] = 10;
      final filterBit = SensormaticPosDetacher(
        host: '192.168.68.60',
        posId: 'kiosk5',
        soldMark: DetacherSoldMark.filterBit,
        client: app.client,
      );
      await filterBit.open(reference: 'R-1', epcs: epcs);
      expect(app.configWrites, isEmpty);
    });

    test(
      'the default is restored after a reader used the filter bit',
      () async {
        app.posconfig['SoldBits'] = 1;
        app.posconfig['SoldBitsPointer'] = 10;
        await detacher.open(reference: 'R-1', epcs: epcs);
        expect(app.configWrites.single['SoldBits'], 16);
        expect(app.configWrites.single['SoldBitsPointer'], 0);
      },
    );

    test('a rejected config write stops the session from starting', () async {
      final strict = MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({'SoldBits': 16, 'SoldBitsPointer': 0}),
            200,
          );
        }
        return http.Response(
          'Error 400: Bad Request\n{"RunTimeError":"Soldbits settings are invalid"}',
          400,
        );
      });
      final filterBit = SensormaticPosDetacher(
        host: '192.168.68.60',
        posId: 'kiosk5',
        soldMark: DetacherSoldMark.filterBit,
        client: strict,
      );
      await expectLater(
        filterBit.open(reference: 'R-1', epcs: epcs),
        throwsA(isA<DetacherException>()),
      );
    });
  });
}
