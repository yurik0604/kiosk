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
import '../domain/sold_mark_apply.dart';
import '../domain/sold_mark_restore.dart';
import '../domain/tag_mark_codec.dart';

final _log = AppLogger.instance;

enum TagRestorePhase {
  idle,

  /// Reading the tags in the bucket and picking out the ones to rewrite.
  scanning,

  /// Rewriting every picked tag at once.
  rewriting,

  /// Finished (possibly with nothing to rewrite, or some tags failed).
  done,

  /// The pass could not run (e.g. the reader isn't connected).
  failed,
}

enum TagRestoreItemStatus {
  pending,
  rewritten,
  failed,

  /// Deactivate only: a tag read that already carries the sold mark — left as
  /// it is.
  alreadyDeactivated,

  /// Deactivate only: a tag the mark can't be put on (and taken off again) —
  /// not a store tag; left as it is.
  cannotDeactivate,
}

/// One tag found in the bucket: one the pass rewrites (restore takes its sold
/// mark off, deactivate puts it on) — or, on deactivate, one it leaves as it
/// is ([TagRestoreItemStatus.alreadyDeactivated] or
/// [TagRestoreItemStatus.cannotDeactivate], [fromEpc] == [toEpc]).
///
/// [isLeftAsIs] tells the two kinds apart from the tags the pass rewrites.
class TagRestoreItem {
  const TagRestoreItem({
    required this.fromEpc,
    required this.toEpc,
    this.status = TagRestoreItemStatus.pending,
    this.message,
    this.productEpc,
  });

  /// The tag's EPC as read.
  final String fromEpc;

  /// The EPC it gets.
  final String toEpc;

  final TagRestoreItemStatus status;

  /// Why the rewrite failed (null otherwise).
  final String? message;

  /// A tag the deactivate pass doesn't write (already marked, or can't be).
  bool get isLeftAsIs =>
      status == TagRestoreItemStatus.alreadyDeactivated ||
      status == TagRestoreItemStatus.cannotDeactivate;

  /// The EPC that names the tag's product, when it is neither [fromEpc] nor
  /// [toEpc]: a tag already carrying the sold mark has its own EPC only with
  /// the mark taken off.
  final String? productEpc;

  TagRestoreItem withResult(TagWriteResult result) => TagRestoreItem(
    fromEpc: fromEpc,
    toEpc: toEpc,
    productEpc: productEpc,
    status: result.ok
        ? TagRestoreItemStatus.rewritten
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

  /// The tags to rewrite found, in the order they were read.
  final List<TagRestoreItem> items;

  /// Every distinct tag read in the bucket (marked or not).
  final int tagsSeen;

  final String? error;

  bool get isBusy =>
      phase == TagRestorePhase.scanning || phase == TagRestorePhase.rewriting;

  /// The tags the pass rewrites (all but the ones it leaves as they are).
  List<TagRestoreItem> get toRewrite => [
    for (final item in items)
      if (!item.isLeftAsIs) item,
  ];

  /// The tags the deactivate pass leaves as they are.
  int get leftAsIsCount => items.where((i) => i.isLeftAsIs).length;

  int get rewrittenCount =>
      items.where((i) => i.status == TagRestoreItemStatus.rewritten).length;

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

/// Takes the detacher's sold mark off tags ([TagMarkMode.restore], so they can
/// be put back on items) or puts it on ([TagMarkMode.deactivate], so they read
/// as sold).
///
/// [start] reads the tags in the bucket for [tagRestoreScanWindowProvider],
/// picks out the ones the mode rewrites under the kiosk's sold mark
/// (`rfid_config.detacher.sold_mark`), then rewrites them all in ONE parallel
/// reader pass — grouped by their current first EPC word — rather than tag by
/// tag. Progress (tags detected, tags rewritten) updates live from the
/// reader's events.
class TagRestoreController extends Notifier<TagRestoreState> {
  TagRestoreController(this.mode);

  final TagMarkMode mode;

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
    final TagMarkCodec codec = switch (mode) {
      TagMarkMode.restore => SoldMarkRestore(soldMark),
      TagMarkMode.deactivate => SoldMarkApply(soldMark),
    };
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

      final items = state.toRewrite;
      if (items.isEmpty) {
        _log.i('Tag ${mode.name}: no tags to rewrite among ${state.tagsSeen} read');
        state = state.copyWith(phase: TagRestorePhase.done);
        return;
      }

      state = state.copyWith(phase: TagRestorePhase.rewriting);
      final rewrites = {
        for (final item in items) ?codec.rewriteFor(item.fromEpc),
      };
      _log.i(
        'Tag ${mode.name}: rewriting ${items.length} tag(s) in one pass '
        '(${rewrites.join(", ")})',
      );
      final results = await reader.rewriteEpcWords(
        rewrites.toList(),
        expected: {for (final item in items) item.fromEpc},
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
                      epc: item.fromEpc,
                      ok: false,
                      message: 'Tag not found',
                    ),
                  )
                : item,
        ],
      );
      _log.i(
        'Tag ${mode.name}: ${state.rewrittenCount}/${items.length} '
        'rewritten'
        '${state.leftAsIsCount > 0 ? ', ${state.leftAsIsCount} left as is' : ''}'
        '${state.failedCount > 0 ? ', ${state.failedCount} failed' : ''}',
      );
    } catch (e, st) {
      _log.e('Tag ${mode.name} failed', error: e, stackTrace: st);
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

  void _onEvent(ReaderEvent event, TagMarkCodec codec) {
    switch (event) {
      case ReaderTagsEvent(:final tags)
          when state.phase == TagRestorePhase.scanning:
        var items = state.items;
        var seen = state.tagsSeen;
        for (final tag in tags) {
          final epc = tag.epc.toUpperCase();
          if (!_seen.add(epc)) continue;
          seen++;
          final rewritten = codec.rewrittenEpc(epc);
          if (rewritten != null) {
            items = [...items, TagRestoreItem(fromEpc: epc, toEpc: rewritten)];
          } else if (mode == TagMarkMode.deactivate) {
            // Shown too, left as they are: marked already (its product named
            // by its EPC with the mark taken off), or not a store tag.
            final unmarked = SoldMarkRestore(soldMark).restoredEpc(epc);
            items = [
              ...items,
              TagRestoreItem(
                fromEpc: epc,
                toEpc: epc,
                status: unmarked != null
                    ? TagRestoreItemStatus.alreadyDeactivated
                    : TagRestoreItemStatus.cannotDeactivate,
                productEpc: unmarked,
              ),
            ];
          }
        }
        state = state.copyWith(items: items, tagsSeen: seen);
      case ReaderWriteEvent(:final result)
          when state.phase == TagRestorePhase.rewriting:
        _applyResult(result, codec);
      default:
        break;
    }
  }

  /// Record one tag's rewrite outcome. A rewritten tag stays rewritten (a late
  /// retry report can't undo it); a tag rewritten that wasn't seen in the scan
  /// (placed in the bucket meanwhile) is added.
  void _applyResult(TagWriteResult result, TagMarkCodec codec) {
    final epc = result.epc.toUpperCase();
    final index = state.items.indexWhere((i) => i.fromEpc == epc);
    if (index < 0) {
      final rewritten = codec.rewrittenEpc(epc);
      if (rewritten == null) return;
      state = state.copyWith(
        items: [
          ...state.items,
          TagRestoreItem(fromEpc: epc, toEpc: rewritten).withResult(result),
        ],
      );
      return;
    }
    final current = state.items[index];
    if (current.status == TagRestoreItemStatus.rewritten ||
        current.isLeftAsIs) {
      return;
    }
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

/// How long the bucket is read to find the tags to rewrite.
final tagRestoreScanWindowProvider = Provider<Duration>(
  (_) => const Duration(seconds: 3),
);

/// One per [TagMarkMode], scoped to its screen: leaving it stops any inventory
/// still running.
final tagMarkControllerProvider = NotifierProvider.autoDispose
    .family<TagRestoreController, TagRestoreState, TagMarkMode>(
      TagRestoreController.new,
    );

/// The Restore tags screen's pass.
final tagRestoreControllerProvider = tagMarkControllerProvider(
  TagMarkMode.restore,
);

/// The Deactivate tags screen's pass.
final tagDeactivateControllerProvider = tagMarkControllerProvider(
  TagMarkMode.deactivate,
);
