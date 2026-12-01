import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/data/detach_controller.dart';
import 'package:kiosk/src/features/detacher/data/detacher_registry.dart';
import 'package:kiosk/src/features/detacher/domain/detacher.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_vendor.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader_controller.dart';
import 'package:kiosk/src/features/rfid/domain/reader_status.dart';

/// The kiosk's reader: connected, and logging hand-over calls into [log].
class _FakeReader extends RfidReaderController {
  _FakeReader(this.log);
  final List<String> log;

  @override
  RfidReaderState build() =>
      const RfidReaderState(status: ReaderStatus.connected);

  @override
  Future<void> disconnect() async {
    log.add('reader.disconnect');
    state = state.copyWith(status: ReaderStatus.disconnected);
  }

  @override
  Future<void> connect() async {
    log.add('reader.connect');
    state = state.copyWith(status: ReaderStatus.connected);
  }
}

/// A scripted detacher: [snapshots] are returned by open/poll in turn (the
/// last one repeats); close returns the last one.
class _FakeDetacher implements Detacher {
  _FakeDetacher(this.log, this.snapshots, {this.openError});
  final List<String> log;
  final List<DetachSnapshot> snapshots;
  DetacherException? openError;
  List<String> openedWith = const [];
  int _next = 0;

  DetachSnapshot _take() =>
      snapshots[_next < snapshots.length ? _next++ : snapshots.length - 1];

  @override
  DetacherVendor get vendor => DetacherVendor.sensormaticIdkm1000;

  @override
  Duration settleAfterRelease = Duration.zero;

  @override
  bool get needsReaderHandover => true;

  @override
  Future<DetachSnapshot> open({
    required String reference,
    required List<String> epcs,
  }) async {
    log.add('open $reference');
    openedWith = epcs;
    final error = openError;
    if (error != null) throw error;
    return _take();
  }

  @override
  Future<DetachSnapshot> poll() async {
    log.add('poll');
    return _take();
  }

  @override
  Future<DetachSnapshot> close() async {
    log.add('close');
    return snapshots.last;
  }

  @override
  Future<void> abandon() async => log.add('abandon');

  @override
  Future<DetacherWarmUp> warmUp() async {
    log.add('warmUp');
    return DetacherWarmUp.ready;
  }

  @override
  void dispose() {}
}

DetachSnapshot _snap(Map<String, DetachItemStatus> statuses) => DetachSnapshot(
  items: [
    for (final e in statuses.entries) DetachItem(epc: e.key, status: e.value),
  ],
);

const _tags = [
  DetachTag(cartEpc: 'A1', tagEpc: 'A1'),
  // Masked by deactivation: sent with its new EPC.
  DetachTag(cartEpc: '3036B2', tagEpc: '1111B2'),
];

const _waiting = {
  'A1': DetachItemStatus.waiting,
  '1111B2': DetachItemStatus.waiting,
};

void main() {
  late List<String> log;

  ProviderContainer containerWith(_FakeDetacher detacher) {
    final container = ProviderContainer(
      overrides: [
        detacherSelectionProvider.overrideWithValue(
          DetacherSelection.ready(detacher),
        ),
        detachTagsProvider.overrideWithValue(_tags),
        rfidReaderControllerProvider.overrideWith(() => _FakeReader(log)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() => log = []);

  testWidgets('hands the reader over, detaches every tag, then takes it back', (
    tester,
  ) async {
    final detacher = _FakeDetacher(log, [
      _snap(_waiting),
      _snap({
        'A1': DetachItemStatus.detached,
        '1111B2': DetachItemStatus.waiting,
      }),
      _snap({
        'A1': DetachItemStatus.detached,
        '1111B2': DetachItemStatus.detached,
      }),
    ]);
    final container = containerWith(detacher);
    final controller = container.read(detachControllerProvider.notifier);
    expect(controller.isApplicable, isTrue);

    await controller.start(reference: 'R-7');
    expect(
      container.read(detachControllerProvider).phase,
      DetachPhase.detaching,
    );
    expect(container.read(detachControllerProvider).holdItems, isTrue);
    expect(detacher.openedWith, ['A1', '1111B2']);

    await tester.pump(DetachController.pollInterval);
    expect(container.read(detachControllerProvider).releasedCount, 1);
    await tester.pump(DetachController.pollInterval);

    // Every tag is off, but the step stays open until the shopper ends it.
    expect(container.read(detachControllerProvider).releasedCount, 2);
    expect(
      container.read(detachControllerProvider).phase,
      DetachPhase.detaching,
    );
    await controller.finish();

    final state = container.read(detachControllerProvider);
    expect(state.phase, DetachPhase.done);
    expect(state.holdItems, isFalse);
    expect(state.releasedCount, 2);
    expect(state.cartEpcFor('1111B2'), '3036B2');
    // The items left the basket for the detacher.
    expect(
      container.read(detachControllerProvider.notifier).itemsTakenToDetacher,
      isTrue,
    );
    expect(log, [
      'reader.disconnect',
      'open R-7',
      'poll',
      'poll',
      'close',
      'reader.connect',
    ]);
    expect(
      container.read(rfidReaderControllerProvider).status,
      ReaderStatus.connected,
    );
  });

  testWidgets('no hard tags in the basket → ends at once, nothing to show', (
    tester,
  ) async {
    final detacher = _FakeDetacher(log, [
      _snap({
        'A1': DetachItemStatus.notDetachable,
        '1111B2': DetachItemStatus.notDetachable,
      }),
    ]);
    final container = containerWith(detacher);

    await container
        .read(detachControllerProvider.notifier)
        .start(reference: 'R-1');

    final state = container.read(detachControllerProvider);
    expect(state.phase, DetachPhase.done);
    expect(state.hardTagItems, isEmpty);
    expect(log, ['reader.disconnect', 'open R-1', 'close', 'reader.connect']);
    // Nothing to detach: the items are still in the basket.
    expect(
      container.read(detachControllerProvider.notifier).itemsTakenToDetacher,
      isFalse,
    );
  });

  testWidgets('the shopper can end the step with tags still attached', (
    tester,
  ) async {
    final detacher = _FakeDetacher(log, [_snap(_waiting)]);
    final container = containerWith(detacher);
    final controller = container.read(detachControllerProvider.notifier);

    await controller.start(reference: 'R-2');
    await controller.finish();

    expect(container.read(detachControllerProvider).phase, DetachPhase.done);
    expect(log.sublist(log.length - 2), ['close', 'reader.connect']);

    // The poll timer is gone: time passing does nothing.
    final calls = log.length;
    await tester.pump(DetachController.pollInterval * 3);
    expect(log, hasLength(calls));
  });

  testWidgets('a detacher that cannot be armed fails, restores the reader, '
      'and can be retried', (tester) async {
    final detacher = _FakeDetacher(log, [
      _snap({
        'A1': DetachItemStatus.detached,
        '1111B2': DetachItemStatus.detached,
      }),
    ], openError: const DetacherException('POST /transaction timed out'));
    final container = containerWith(detacher);
    final controller = container.read(detachControllerProvider.notifier);

    await controller.start(reference: 'R-3');
    var state = container.read(detachControllerProvider);
    expect(state.phase, DetachPhase.failed);
    expect(state.holdItems, isTrue);
    expect(state.error, contains('timed out'));
    expect(log, ['reader.disconnect', 'open R-3', 'abandon', 'reader.connect']);

    detacher.openError = null;
    await controller.retry();
    state = container.read(detachControllerProvider);
    expect(state.phase, DetachPhase.done);
    expect(log.where((e) => e == 'open R-3'), hasLength(2));
    expect(log.last, 'reader.connect');
  });

  testWidgets('continuing past a failure lets the flow go on', (tester) async {
    final detacher = _FakeDetacher(log, [
      _snap(_waiting),
    ], openError: const DetacherException('down'));
    final container = containerWith(detacher);
    final controller = container.read(detachControllerProvider.notifier);

    await controller.start(reference: 'R-4');
    controller.skip();
    expect(container.read(detachControllerProvider).phase, DetachPhase.done);
  });

  testWidgets('reset mid-session ends it and takes the reader back', (
    tester,
  ) async {
    final detacher = _FakeDetacher(log, [_snap(_waiting)]);
    final container = containerWith(detacher);
    final controller = container.read(detachControllerProvider.notifier);

    await controller.start(reference: 'R-5');
    controller.reset();
    await tester.pump();

    expect(container.read(detachControllerProvider).phase, DetachPhase.idle);
    expect(log.sublist(log.length - 2), ['abandon', 'reader.connect']);
  });

  testWidgets('not applicable without a detacher or without tagged items', (
    tester,
  ) async {
    final none = ProviderContainer(
      overrides: [
        detacherSelectionProvider.overrideWithValue(
          DetacherSelection.select(null, posId: 'k'),
        ),
        detachTagsProvider.overrideWithValue(_tags),
      ],
    );
    addTearDown(none.dispose);
    expect(none.read(detachControllerProvider.notifier).isApplicable, isFalse);

    final empty = ProviderContainer(
      overrides: [
        detacherSelectionProvider.overrideWithValue(
          DetacherSelection.ready(_FakeDetacher(log, [_snap(_waiting)])),
        ),
        detachTagsProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(empty.dispose);
    expect(empty.read(detachControllerProvider.notifier).isApplicable, isFalse);
  });

  testWidgets('stays open after the last tag, until the shopper ends it', (
    tester,
  ) async {
    final detacher = _FakeDetacher(log, [
      _snap(_waiting),
      _snap({
        'A1': DetachItemStatus.detached,
        '1111B2': DetachItemStatus.detached,
      }),
    ]);
    final container = containerWith(detacher);
    final controller = container.read(detachControllerProvider.notifier);
    await controller.start(reference: 'R-8');

    // Every tag is off, a while ago, and the step is still open: the shopper
    // may want another try at a tag.
    await tester.pump(const Duration(seconds: 30));
    expect(
      container.read(detachControllerProvider).phase,
      DetachPhase.detaching,
    );
    expect(container.read(detachControllerProvider).releasedCount, 2);
    expect(log, isNot(contains('close')));

    await controller.finish();
    expect(container.read(detachControllerProvider).phase, DetachPhase.done);
    expect(log.sublist(log.length - 2), ['close', 'reader.connect']);
  });

  testWidgets('waits for the detacher to settle before ending the session', (
    tester,
  ) async {
    final detacher = _FakeDetacher(log, [
      _snap(_waiting),
      _snap({
        'A1': DetachItemStatus.detached,
        '1111B2': DetachItemStatus.detached,
      }),
    ])..settleAfterRelease = const Duration(seconds: 5);
    final container = containerWith(detacher);

    final controller = container.read(detachControllerProvider.notifier);
    await controller.start(reference: 'R-6');
    await tester.pump(DetachController.pollInterval);
    unawaited(controller.finish());
    await tester.pump();

    // Every tag released, but the detacher is still in its cycle.
    expect(
      container.read(detachControllerProvider).phase,
      DetachPhase.finishing,
    );
    expect(log, isNot(contains('close')));

    await tester.pump(const Duration(seconds: 5));
    expect(log.sublist(log.length - 2), ['close', 'reader.connect']);
    expect(container.read(detachControllerProvider).phase, DetachPhase.done);
  });
}
