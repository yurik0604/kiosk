import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader_controller.dart';
import 'package:kiosk/src/features/rfid/domain/cart_activation.dart';
import 'package:kiosk/src/features/rfid/domain/epc_word_rewrite.dart';
import 'package:kiosk/src/features/rfid/domain/reader_event.dart';
import 'package:kiosk/src/features/rfid/domain/reader_status.dart';
import 'package:kiosk/src/features/rfid/domain/rfid_tag.dart';
import 'package:kiosk/src/features/rfid/domain/tag_write_result.dart';
import 'package:kiosk/src/features/tag_restore/data/tag_restore_controller.dart';
import 'package:kiosk/src/features/tag_restore/domain/tag_mark_codec.dart';

/// A connected reader with a scripted bucket: inventory reports [bucket];
/// a rewrite streams a result per expected tag (failing those in [failing])
/// and returns them.
class _FakeReader extends RfidReaderController {
  _FakeReader({this.connected = true});
  final bool connected;

  final _bus = StreamController<ReaderEvent>.broadcast();
  List<String> bucket = const [];
  Set<String> failing = const {};
  final List<String> calls = [];
  List<EpcWordRewrite>? rewrites;
  Set<String>? expected;

  /// States seen while the rewrite runs (to check live progress).
  final List<int> restoredDuringRewrite = [];
  late ProviderContainer container;

  @override
  RfidReaderState build() => RfidReaderState(
    status: connected ? ReaderStatus.idle : ReaderStatus.offline,
  );

  @override
  Stream<ReaderEvent> get events => _bus.stream;

  @override
  Future<void> startInventory([CartActivation? activation]) async {
    calls.add('start');
    scheduleMicrotask(
      () => _bus.add(
        ReaderTagsEvent(
          tags: [
            for (final epc in bucket)
              RfidTag(epc: epc, readTime: DateTime(2026, 12, 1)),
          ],
        ),
      ),
    );
  }

  @override
  Future<void> stopInventory() async => calls.add('stop');

  @override
  Future<List<TagWriteResult>> rewriteEpcWords(
    List<EpcWordRewrite> rewrites, {
    required Set<String> expected,
    int wordPointer = 2,
    Duration window = const Duration(seconds: 5),
  }) async {
    calls.add('rewrite');
    this.rewrites = rewrites;
    this.expected = expected;
    final results = [
      for (final epc in expected)
        TagWriteResult(
          epc: epc,
          ok: !failing.contains(epc),
          code: failing.contains(epc) ? 3 : 0,
          message: failing.contains(epc) ? 'Insufficient power' : null,
        ),
    ];
    for (final r in results) {
      _bus.add(ReaderWriteEvent(result: r));
      await Future<void>.delayed(Duration.zero);
      restoredDuringRewrite.add(
        container.read(tagRestoreControllerProvider).rewrittenCount,
      );
    }
    return results;
  }
}

const _a = 'FFFF0396A81665B52E975001';
const _b = 'FFFF0396A81665B52E975002';
const _c = 'FFFF0C0000455115DDB6DBB7';
const _unmarked = '30360396A81665B52E975004';

void main() {
  late _FakeReader reader;
  late ProviderContainer container;

  ProviderContainer makeContainer(_FakeReader fake) {
    final c = ProviderContainer(
      overrides: [
        rfidReaderControllerProvider.overrideWith(() => fake),
        tagRestoreScanWindowProvider.overrideWithValue(
          const Duration(milliseconds: 50),
        ),
      ],
    );
    addTearDown(c.dispose);
    // Keep the auto-dispose provider alive for the whole test.
    c.listen(tagRestoreControllerProvider, (_, _) {});
    fake.container = c;
    return c;
  }

  setUp(() {
    reader = _FakeReader();
    container = makeContainer(reader);
  });

  TagRestoreState state() => container.read(tagRestoreControllerProvider);
  Future<void> start() =>
      container.read(tagRestoreControllerProvider.notifier).start();

  test('restores every marked tag in one parallel rewrite', () async {
    reader.bucket = const [_a, _b, _c, _unmarked];

    await start();

    expect(reader.calls, ['start', 'stop', 'rewrite']);
    // One parallel rewrite for all marked tags, not one per tag.
    expect(reader.rewrites, {
      const EpcWordRewrite(match: 'FFFF', data: '3036'),
    });
    expect(reader.expected, {_a, _b, _c});
    expect(state().phase, TagRestorePhase.done);
    expect(state().tagsSeen, 4);
    expect(state().items.map((i) => i.toEpc), [
      '30360396A81665B52E975001',
      '30360396A81665B52E975002',
      '30360C0000455115DDB6DBB7',
    ]);
    expect(state().rewrittenCount, 3);
  });

  test('progress updates live while the rewrite runs', () async {
    reader.bucket = const [_a, _b, _c];
    await start();
    expect(reader.restoredDuringRewrite, [1, 2, 3]);
  });

  test('a tag that fails is reported with the reason', () async {
    reader
      ..bucket = const [_a, _b]
      ..failing = const {_b};

    await start();

    expect(state().rewrittenCount, 1);
    expect(state().failedCount, 1);
    final failed = state().items.firstWhere(
      (i) => i.status == TagRestoreItemStatus.failed,
    );
    expect(failed.fromEpc, _b);
    expect(failed.message, 'Insufficient power');
  });

  test('nothing marked → done without writing', () async {
    reader.bucket = const [_unmarked];

    await start();

    expect(reader.calls, ['start', 'stop']);
    expect(state().phase, TagRestorePhase.done);
    expect(state().items, isEmpty);
    expect(state().tagsSeen, 1);
  });

  test('requires a connected reader', () async {
    final offline = _FakeReader(connected: false);
    container = makeContainer(offline);

    await start();

    expect(offline.calls, isEmpty);
    expect(state().phase, TagRestorePhase.failed);
    expect(state().error, contains('not connected'));
  });

  test('deactivate marks every unmarked tag as sold in one rewrite', () async {
    const other = '30360C0000455115DDB6DBB7';
    const foreign = 'E2801190A5020068D7C1AB12';
    reader.bucket = const [_unmarked, _a, other, foreign];
    container.listen(tagDeactivateControllerProvider, (_, _) {});

    await container.read(tagDeactivateControllerProvider.notifier).start();

    final done = container.read(tagDeactivateControllerProvider);
    expect(reader.calls, ['start', 'stop', 'rewrite']);
    // Both 3036… tags get FFFF… at once; the others aren't written.
    expect(reader.rewrites, {
      const EpcWordRewrite(match: '3036', data: 'FFFF'),
    });
    expect(reader.expected, {_unmarked, other});
    expect(done.phase, TagRestorePhase.done);
    expect(done.toRewrite.map((i) => i.toEpc), [
      'FFFF0396A81665B52E975004',
      'FFFF0C0000455115DDB6DBB7',
    ]);
    expect(done.rewrittenCount, 2);
    // The restore screen's pass is a separate one, untouched.
    expect(container.read(tagMarkControllerProvider(TagMarkMode.restore)).phase,
        TagRestorePhase.idle);
  });

  test('deactivate shows the tags that need no deactivation too', () async {
    const foreign = 'E2801190A5020068D7C1AB12';
    reader.bucket = const [_a, foreign];
    container.listen(tagDeactivateControllerProvider, (_, _) {});

    await container.read(tagDeactivateControllerProvider.notifier).start();

    final done = container.read(tagDeactivateControllerProvider);
    // Nothing to write: no rewrite is run at all.
    expect(reader.calls, ['start', 'stop']);
    expect(done.phase, TagRestorePhase.done);
    expect(done.toRewrite, isEmpty);
    expect(done.leftAsIsCount, 2);
    final marked = done.items.firstWhere((i) => i.fromEpc == _a);
    expect(marked.status, TagRestoreItemStatus.alreadyDeactivated);
    expect(marked.toEpc, _a, reason: 'left as it is');
    // Its product is named by its EPC without the mark.
    expect(marked.productEpc, '30360396A81665B52E975001');
    final other = done.items.firstWhere((i) => i.fromEpc == foreign);
    expect(other.status, TagRestoreItemStatus.cannotDeactivate);
    expect(other.productEpc, isNull);
  });

  test('restore lists only the marked tags', () async {
    reader.bucket = const [_a, _unmarked];
    await start();
    expect(state().items.map((i) => i.fromEpc), [_a]);
    expect(state().leftAsIsCount, 0);
  });
}
