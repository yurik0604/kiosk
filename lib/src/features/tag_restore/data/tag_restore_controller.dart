import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../detacher/domain/detacher_config.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../rfid/domain/cart_activation.dart';
import '../../rfid/domain/reader_event.dart';
import '../../rfid/domain/reader_status.dart';
import '../../rfid/domain/tag_write_result.dart';
import '../domain/sold_mark_restore.dart';

final _log = AppLogger.instance;

enum TagRestorePhase {
  idle,

  /// Reading the tags in the bucket and picking out the sold-marked ones.
  scanning,

  /// Rewriting every sold-marked tag at once.
  restoring,

  /// Finished (possibly with nothing to restore, or some tags failed).
  done,

  /// The restore could not run (e.g. the reader isn't connected).
  failed,
}

enum TagRestoreItemStatus { pending, restored, failed }

/// One sold-marked tag found in the bucket.
class TagRestoreItem {
  const TagRestoreItem({
    required this.soldEpc,
    required this.restoredEpc,
    this.status = TagRestoreItemStatus.pending,
    this.message,
  });

  /// The tag's EPC as read (with the sold mark).
  final String soldEpc;

  /// The EPC it gets back.
  final String restoredEpc;

  final TagRestoreItemStatus status;

  /// Why the rewrite failed (null otherwise).
  final String? message;

  TagRestoreItem withResult(TagWriteResult result) => TagRestoreItem(
    soldEpc: soldEpc,
    restoredEpc: restoredEpc,
    status: result.ok
        ? TagRestoreItemStatus.restored
        : TagRestoreItemStatus.failed,
    message: result.ok ? null : result.message,
  );
}

class TagRestoreState {
  const TagRestoreState({
    this.phase = TagRestorePhase.idle,
    this.items = const [],
    this.tagsSeen = 0,
    this.error,
  });

  final TagRestorePhase phase;

  /// The sold-marked tags found, in the order they were read.
  final List<TagRestoreItem> items;

  /// Every distinct tag read in the bucket (marked or not).
  final int tagsSeen;

  final String? error;

  bool get isBusy =>
      phase == TagRestorePhase.scanning || phase == TagRestorePhase.restoring;

  int get restoredCount =>
      items.where((i) => i.status == TagRestoreItemStatus.restored).length;

  int get failedCount =>
      items.where((i) => i.status == TagRestoreItemStatus.failed).length;

  TagRestoreState copyWith({
    TagRestorePhase? phase,
    List<TagRestoreItem>? items,
    int? tagsSeen,
    String? error,
  }) => TagRestoreState(
    phase: phase ?? this.phase,
    items: items ?? this.items,
    tagsSeen: tagsSeen ?? this.tagsSeen,
    error: error ?? this.error,
  );
}

/// Restores tags a detacher marked as sold, so they can be put back on items.
///
/// [start] reads the tags in the bucket for [tagRestoreScanWindowProvider],
/// picks out the ones carrying the kiosk's sold mark
/// (`rfid_config.detacher.sold_mark`), then rewrites them all in ONE parallel
/// reader pass — grouped by their current first EPC word — rather than tag by
/// tag. Progress (tags detected, tags restored) updates live from the reader's
/// events.
class TagRestoreController extends Notifier<TagRestoreState> {
  /// How long the parallel rewrite may take before unfinished tags fail.
  static const writeWindow = Duration(seconds: 6);

  StreamSubscription<ReaderEvent>? _events;
  final Set<String> _seen = {};
  bool _inventoryRunning = false;

  @override
  TagRestoreState build() {
    ref.onDispose(() {
      _events?.cancel();
      if (_inventoryRunning) {
        unawaited(
          ref.read(rfidReaderControllerProvider.notifier).stopInventory(),
        );
      }
    });
    return const TagRestoreState();
  }

  /// The sold mark of this kiosk's detacher (the detacher default when unset).
  DetacherSoldMark get soldMark =>
      ref.read(kioskControllerProvider).kiosk?.rfidConfig.detacher.soldMark ??
      DetacherSoldMark.firstWord;

  Future<void> start() async {
    if (state.isBusy) return;
    if (!ref.read(rfidReaderControllerProvider).status.isConnected) {
      state = const TagRestoreState(
        phase: TagRestorePhase.failed,
        error: 'The reader is not connected',
      );
      return;
    }
    final reader = ref.read(rfidReaderControllerProvider.notifier);
    final codec = SoldMarkRestore(soldMark);
    _seen.clear();
    state = const TagRestoreState(phase: TagRestorePhase.scanning);
    _events = reader.events.listen((event) => _onEvent(event, codec));

    try {
      await reader.startInventory(CartActivation.disabled);
      _inventoryRunning = true;
      await Future<void>.delayed(ref.read(tagRestoreScanWindowProvider));
      await reader.stopInventory();
      _inventoryRunning = false;
      if (ref.read(rfidReaderControllerProvider).status == ReaderStatus.error) {
        throw StateError(
          ref.read(rfidReaderControllerProvider).lastError ??
              'The reader could not read the tags',
        );
      }

      final items = state.items;
      if (items.isEmpty) {
        _log.i('Tag restore: no marked tags among ${state.tagsSeen} read');
        state = state.copyWith(phase: TagRestorePhase.done);
        return;
      }

      state = state.copyWith(phase: TagRestorePhase.restoring);
      final rewrites = {
        for (final item in items) ?codec.rewriteFor(item.soldEpc),
      };
      _log.i(
        'Tag restore: rewriting ${items.length} tag(s) in one pass '
        '(${rewrites.join(", ")})',
      );
      final results = await reader.rewriteEpcWords(
        rewrites.toList(),
        expected: {for (final item in items) item.soldEpc},
        window: writeWindow,
      );
      for (final result in results) {
        _applyResult(result, codec);
      }
      // Anything still pending got no answer within the window.
      state = state.copyWith(
        phase: TagRestorePhase.done,
        items: [
          for (final item in state.items)
            item.status == TagRestoreItemStatus.pending
                ? item.withResult(
                    TagWriteResult(
                      epc: item.soldEpc,
                      ok: false,
                      message: 'Tag not found',
                    ),
                  )
                : item,
        ],
      );
      _log.i(
        'Tag restore: ${state.restoredCount}/${state.items.length} restored'
        '${state.failedCount > 0 ? ', ${state.failedCount} failed' : ''}',
      );
    } catch (e, st) {
      _log.e('Tag restore failed', error: e, stackTrace: st);
      if (_inventoryRunning) {
        await reader.stopInventory();
        _inventoryRunning = false;
      }
      state = state.copyWith(
        phase: TagRestorePhase.failed,
        error: e is StateError ? e.message : e.toString(),
      );
    } finally {
      await _events?.cancel();
      _events = null;
    }
  }

  void _onEvent(ReaderEvent event, SoldMarkRestore codec) {
    switch (event) {
      case ReaderTagsEvent(:final tags)
          when state.phase == TagRestorePhase.scanning:
        var items = state.items;
        var seen = state.tagsSeen;
        for (final tag in tags) {
          final epc = tag.epc.toUpperCase();
          if (!_seen.add(epc)) continue;
          seen++;
          final restored = codec.restoredEpc(epc);
          if (restored != null) {
            items = [
              ...items,
              TagRestoreItem(soldEpc: epc, restoredEpc: restored),
            ];
          }
        }
        state = state.copyWith(items: items, tagsSeen: seen);
      case ReaderWriteEvent(:final result)
          when state.phase == TagRestorePhase.restoring:
        _applyResult(result, codec);
      default:
        break;
    }
  }

  /// Record one tag's rewrite outcome. A restored tag stays restored (a late
  /// retry report can't undo it); a tag rewritten that wasn't seen in the scan
  /// (placed in the bucket meanwhile) is added.
  void _applyResult(TagWriteResult result, SoldMarkRestore codec) {
    final epc = result.epc.toUpperCase();
    final index = state.items.indexWhere((i) => i.soldEpc == epc);
    if (index < 0) {
      final restored = codec.restoredEpc(epc);
      if (restored == null) return;
      state = state.copyWith(
        items: [
          ...state.items,
          TagRestoreItem(
            soldEpc: epc,
            restoredEpc: restored,
          ).withResult(result),
        ],
      );
      return;
    }
    final current = state.items[index];
    if (current.status == TagRestoreItemStatus.restored) return;
    state = state.copyWith(
      items: [...state.items]..[index] = current.withResult(result),
    );
  }

  /// Back to idle for another batch.
  void reset() {
    if (state.isBusy) return;
    state = const TagRestoreState();
  }
}

/// How long the bucket is read to find the marked tags.
final tagRestoreScanWindowProvider = Provider<Duration>(
  (_) => const Duration(seconds: 3),
);

/// Scoped to the restore screen: leaving it stops any inventory still running.
final tagRestoreControllerProvider =
    NotifierProvider.autoDispose<TagRestoreController, TagRestoreState>(
      TagRestoreController.new,
    );
