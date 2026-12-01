import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/data/detacher_warm_up.dart';
import 'package:kiosk/src/features/detacher/domain/detacher.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_vendor.dart';

/// A detacher whose warm-ups answer from [results] in order (the last one
/// repeats).
class _ScriptedDetacher implements Detacher {
  _ScriptedDetacher(this.results);

  final List<DetacherWarmUp> results;
  final List<String> log = [];
  int _warmUps = 0;

  @override
  DetacherVendor get vendor => DetacherVendor.sensormaticIdkm1000;

  @override
  bool get needsReaderHandover => true;

  @override
  Duration get settleAfterRelease => Duration.zero;

  @override
  Future<void> abandon() async => log.add('abandon');

  @override
  Future<DetacherWarmUp> warmUp() async {
    log.add('warmUp');
    final i = _warmUps++;
    return results[i < results.length ? i : results.length - 1];
  }

  @override
  Future<DetachSnapshot> open({
    required String reference,
    required List<String> epcs,
  }) => throw UnimplementedError();

  @override
  Future<DetachSnapshot> poll() => throw UnimplementedError();

  @override
  Future<DetachSnapshot> close() => throw UnimplementedError();

  @override
  void dispose() {}
}

void main() {
  const retryDelay = Duration(milliseconds: 5);

  test('ends a stale session, then warms up once when reachable', () async {
    final d = _ScriptedDetacher([DetacherWarmUp.ready]);
    expect(
      await warmUpDetacher(d, retryDelay: retryDelay),
      DetacherWarmUp.ready,
    );
    expect(d.log, ['abandon', 'warmUp']);
  });

  test('waits for a reader that is still booting', () async {
    final d = _ScriptedDetacher([
      DetacherWarmUp.unreachable,
      DetacherWarmUp.unreachable,
      DetacherWarmUp.ready,
    ]);
    expect(
      await warmUpDetacher(d, retryDelay: retryDelay),
      DetacherWarmUp.ready,
    );
    expect(d.log, ['abandon', 'warmUp', 'warmUp', 'warmUp']);
  });

  test('a detacher that answers with an error is not retried', () async {
    final d = _ScriptedDetacher([DetacherWarmUp.failed]);
    expect(
      await warmUpDetacher(d, retryDelay: retryDelay),
      DetacherWarmUp.failed,
    );
    expect(d.log, ['abandon', 'warmUp']);
  });

  test('gives up at the deadline', () async {
    final d = _ScriptedDetacher([DetacherWarmUp.unreachable]);
    expect(
      await warmUpDetacher(
        d,
        retryDelay: retryDelay,
        deadline: const Duration(milliseconds: 40),
      ),
      DetacherWarmUp.unreachable,
    );
    expect(d.log.where((e) => e == 'warmUp').length, greaterThan(1));
  });

  test('stops retrying once cancelled (e.g. the reader moved)', () async {
    var cancelled = false;
    final d = _ScriptedDetacher([DetacherWarmUp.unreachable]);
    final result = warmUpDetacher(
      d,
      retryDelay: const Duration(milliseconds: 20),
      isCancelled: () => cancelled,
    );
    cancelled = true;
    expect(await result, DetacherWarmUp.unreachable);
    expect(d.log, ['abandon', 'warmUp']);
  });
}
