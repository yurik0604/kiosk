import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../checkout/data/deactivation_controller.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../rfid/domain/deactivation_config.dart';
import '../../rfid/domain/reader_status.dart';
import '../../session/data/session_controller.dart';
import '../domain/detacher.dart';
import 'detacher_registry.dart';

final _log = AppLogger.instance;

enum DetachPhase {
  idle,

  /// Releasing the reader and arming the detacher.
  preparing,

  /// Waiting for the shopper to put the paid hard-tagged items on the
  /// detacher.
  detaching,

  /// Ending the session and taking the reader back.
  finishing,

  /// Finished, or there was nothing to detach — the flow continues.
  done,

  /// The detacher could not be armed or stopped answering. The reader is
  /// already taken back; the shopper can retry or continue (and see staff).
  failed,
}

/// A paid tag to detach: the EPC it was added to the cart with, and the EPC it
/// carries now (deactivation may have rewritten it).
class DetachTag {
  const DetachTag({required this.cartEpc, required this.tagEpc});

  final String cartEpc;
  final String tagEpc;
}

class DetachState {
  const DetachState({
    this.phase = DetachPhase.idle,
    this.items = const [],
    this.unexpected = const [],
    this.cartEpcs = const {},
    this.error,
  });

  final DetachPhase phase;

  /// Every paid tag sent to the detacher, by its current EPC.
  final List<DetachItem> items;

  /// Tags presented to the detacher that are not paid for.
  final List<String> unexpected;

  /// Current tag EPC → the EPC its cart line was added with.
  final Map<String, String> cartEpcs;

  final String? error;

  /// The paid tags the shopper has to detach (hard tags only).
  List<DetachItem> get hardTagItems => items
      .where((i) => i.status != DetachItemStatus.notDetachable)
      .toList(growable: false);

  int get releasedCount => items.where((i) => i.status.isReleased).length;

  /// The cart EPC for a tag EPC reported by the detacher.
  String cartEpcFor(String tagEpc) => cartEpcs[tagEpc] ?? tagEpc;

  /// The shopper must stay at the kiosk: paid tags may still be attached.
  bool get holdItems =>
      phase == DetachPhase.preparing ||
      phase == DetachPhase.detaching ||
      phase == DetachPhase.finishing ||
      phase == DetachPhase.failed;

  DetachState copyWith({
    DetachPhase? phase,
    List<DetachItem>? items,
    List<String>? unexpected,
    String? error,
  }) {
    return DetachState(
      phase: phase ?? this.phase,
      items: items ?? this.items,
      unexpected: unexpected ?? this.unexpected,
      cartEpcs: cartEpcs,
      error: error ?? this.error,
    );
  }
}

/// The paid tags of the current sale, with the EPC each carries now: a tag the
/// deactivation step masked is sent with its new EPC, since the detacher
/// matches what it reads off the tag.
final detachTagsProvider = Provider<List<DetachTag>>((ref) {
  final cartEpcs = ref.watch(
    sessionControllerProvider.select(
      (s) => s.items.map((i) => i.epc).whereType<String>().toList(),
    ),
  );
  final masking =
      ref.watch(
        kioskControllerProvider.select((s) => s.kiosk?.rfidConfig.deactivation),
      ) ??
      DeactivationConfig.disabled;
  final masked = {
    for (final r in ref.watch(deactivationControllerProvider).results)
      if (r.ok) r.epc.toUpperCase(),
  };
  return [
    for (final epc in cartEpcs)
      DetachTag(
        cartEpc: epc,
        tagEpc: masked.contains(epc.toUpperCase())
            ? masking.maskedEpc(epc)
            : epc,
      ),
  ];
});

/// Runs the post-sale "detach your items" step: one detacher session per sale.
///
/// When the detacher drives the reader itself, the kiosk's reader connection
/// is released for the session and restored afterwards — on every exit path,
/// so a failed detach never leaves the kiosk without its reader.
class DetachController extends Notifier<DetachState> {
  static const pollInterval = Duration(seconds: 1);

  /// Last-resort backstop: with no tag released for this long, the session
  /// ends on its own so a kiosk can never stay stuck on the step. Normally the
  /// screen's "Are you still there?" warning (after a minute idle) ends it
  /// first, or the shopper does ("I'm done").
  static const inactivityLimit = Duration(minutes: 10);

  /// How long to wait for the reader to report it has disconnected.
  static const readerReleaseTimeout = Duration(seconds: 6);

  /// Consecutive failed polls before the session counts as lost.
  static const maxPollFailures = 5;

  Detacher? _detacher;
  String? _reference;
  Timer? _pollTimer;
  bool _polling = false;
  int _pollFailures = 0;
  bool _readerReleased = false;
  DateTime _lastProgress = DateTime.now();

  /// When the latest tag was released (null when none yet this session).
  DateTime? _lastReleaseAt;

  /// Bumped per session; async work from an older session drops its results.
  int _generation = 0;

  @override
  DetachState build() {
    ref.onDispose(_stopPolling);
    return const DetachState();
  }

  /// Whether this sale needs the detach step: a detacher is ready and the
  /// basket has tagged items.
  bool get isApplicable {
    final selection = ref.read(detacherSelectionProvider);
    final tags = ref.read(detachTagsProvider);
    final applicable = selection.isAvailable && tags.isNotEmpty;
    _log.i(
      'Detach gate: detacher=${selection.status.name}, '
      'tags=${tags.length} → ${applicable ? 'RUN' : 'skip'}',
    );
    return applicable;
  }

  /// Whether this sale had hard-tagged items to detach (whatever the outcome):
  /// the shopper has already taken them out of the basket to put them on the
  /// detacher. Read before [reset].
  bool get itemsTakenToDetacher =>
      state.phase != DetachPhase.idle && state.hardTagItems.isNotEmpty;

  /// Open a detach session for the sale [reference] (its receipt number).
  Future<void> start({required String reference}) async {
    final detacher = ref.read(detacherSelectionProvider).detacher;
    final tags = ref.read(detachTagsProvider);
    if (detacher == null || tags.isEmpty) {
      state = const DetachState(phase: DetachPhase.done);
      return;
    }

    final gen = ++_generation;
    _detacher = detacher;
    _reference = reference;
    _pollFailures = 0;
    _lastReleaseAt = null;
    state = DetachState(
      phase: DetachPhase.preparing,
      items: [
        for (final t in tags)
          DetachItem(epc: t.tagEpc, status: DetachItemStatus.waiting),
      ],
      cartEpcs: {for (final t in tags) t.tagEpc: t.cartEpc},
    );

    try {
      final watch = Stopwatch()..start();
      if (detacher.needsReaderHandover) await _releaseReader();
      final released = watch.elapsedMilliseconds;
      final snapshot = await detacher.open(
        reference: reference,
        epcs: [for (final t in tags) t.tagEpc],
      );
      _log.i(
        'Detacher: session $reference armed in ${watch.elapsedMilliseconds} ms '
        '(reader released in $released ms)',
      );
      if (gen != _generation) return;
      _apply(snapshot);
      if (snapshot.isComplete) {
        // Nothing the shopper has to present (no hard tags in the basket).
        await _finish(gen);
        return;
      }
      state = state.copyWith(phase: DetachPhase.detaching);
      _lastProgress = DateTime.now();
      _pollTimer = Timer.periodic(pollInterval, (_) => _tick(gen));
    } on DetacherException catch (e) {
      _log.e('Detacher: could not open a session for $reference: $e');
      await _fail(gen, e.message);
    }
  }

  /// The shopper is done (some tags may still be attached).
  Future<void> finish() async {
    if (state.phase == DetachPhase.detaching) await _finish(_generation);
  }

  /// Try again after [DetachPhase.failed].
  Future<void> retry() async {
    final reference = _reference;
    if (state.phase != DetachPhase.failed || reference == null) return;
    await start(reference: reference);
  }

  /// Leave a failed detach and let the flow continue (staff will help).
  void skip() {
    if (state.phase != DetachPhase.failed) return;
    _log.w('Detacher: shopper continued past a failed detach ($_reference)');
    state = state.copyWith(phase: DetachPhase.done);
  }

  /// Back to idle for the next sale. A session still open is ended in the
  /// background and the reader taken back.
  void reset() {
    final wasOpen =
        state.phase == DetachPhase.preparing ||
        state.phase == DetachPhase.detaching ||
        state.phase == DetachPhase.finishing;
    _generation++;
    _stopPolling();
    if (wasOpen) {
      final detacher = _detacher;
      unawaited(() async {
        await detacher?.abandon();
        await _restoreReader();
      }());
    }
    state = const DetachState();
  }

  Future<void> _tick(int gen) async {
    if (_polling ||
        gen != _generation ||
        state.phase != DetachPhase.detaching) {
      return;
    }
    _polling = true;
    try {
      final snapshot = await _detacher!.poll();
      if (gen != _generation || state.phase != DetachPhase.detaching) return;
      _pollFailures = 0;
      if (_apply(snapshot)) _lastProgress = DateTime.now();
      // Every tag released still doesn't end the step: the shopper may want
      // another try at a tag that didn't come off, so it's theirs to end
      // ("I'm done"). Only a long idle spell ends it, so the kiosk recovers.
      if (DateTime.now().difference(_lastProgress) > inactivityLimit) {
        _log.w('Detacher: no tag released for $inactivityLimit — ending');
        await _finish(gen);
      }
    } on DetacherException catch (e) {
      _pollFailures++;
      _log.w('Detacher: poll failed ($_pollFailures/$maxPollFailures): $e');
      if (_pollFailures >= maxPollFailures && gen == _generation) {
        _stopPolling();
        await _fail(gen, e.message);
      }
    } finally {
      _polling = false;
    }
  }

  /// Apply [snapshot]; true when a tag was released (or retried) since the
  /// last one.
  bool _apply(DetachSnapshot snapshot) {
    final before = state;
    state = state.copyWith(
      items: snapshot.items,
      unexpected: snapshot.unexpected,
    );
    int retries(List<DetachItem> items) =>
        items.fold(0, (sum, i) => sum + i.retries);
    if (state.releasedCount > before.releasedCount) {
      _lastReleaseAt = DateTime.now();
    }
    return state.releasedCount != before.releasedCount ||
        retries(snapshot.items) != retries(before.items);
  }

  /// End the session, take the reader back, then [DetachPhase.done].
  Future<void> _finish(int gen) async {
    _stopPolling();
    state = state.copyWith(phase: DetachPhase.finishing);
    await _letDetacherSettle();
    if (gen != _generation) return;
    try {
      final summary = await _detacher!.close();
      if (gen == _generation) _apply(summary);
    } on DetacherException catch (e) {
      _log.w('Detacher: could not end session $_reference cleanly: $e');
      await _detacher?.abandon();
    } finally {
      await _restoreReader();
    }
    if (gen != _generation) return;
    final waiting = state.hardTagItems.length - state.releasedCount;
    final log = waiting == 0 ? _log.i : _log.w;
    log(
      'Detacher: session $_reference ended — '
      '${state.releasedCount}/${state.hardTagItems.length} released'
      '${waiting > 0 ? ', $waiting still attached' : ''}'
      '${state.unexpected.isEmpty ? '' : ', unpaid presented: ${state.unexpected.join(", ")}'}',
    );
    state = state.copyWith(phase: DetachPhase.done);
  }

  /// Wait until the detacher has finished its cycle for the latest released
  /// tag. Ending the session sooner leaves it mid-cycle (LED blinking green).
  Future<void> _letDetacherSettle() async {
    final releasedAt = _lastReleaseAt;
    final detacher = _detacher;
    if (releasedAt == null || detacher == null) return;
    final remaining =
        detacher.settleAfterRelease - DateTime.now().difference(releasedAt);
    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  Future<void> _fail(int gen, String error) async {
    await _detacher?.abandon();
    await _restoreReader();
    if (gen != _generation) return;
    state = state.copyWith(phase: DetachPhase.failed, error: error);
  }

  /// Hand the reader over: disconnect and wait until it reports it is off.
  Future<void> _releaseReader() async {
    final status = ref.read(rfidReaderControllerProvider).status;
    if (!status.isConnected && status != ReaderStatus.connecting) return;
    _readerReleased = true;
    await ref.read(rfidReaderControllerProvider.notifier).disconnect();
    final deadline = DateTime.now().add(readerReleaseTimeout);
    while (ref.read(rfidReaderControllerProvider).status.isConnected &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Take the reader back if this controller released it. Reconnecting
  /// re-applies the kiosk's full reader config, which the detacher may have
  /// reset.
  Future<void> _restoreReader() async {
    if (!_readerReleased) return;
    _readerReleased = false;
    try {
      await ref.read(rfidReaderControllerProvider.notifier).connect();
    } catch (e, st) {
      _log.e(
        'Detacher: could not reconnect the reader',
        error: e,
        stackTrace: st,
      );
    }
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }
}

final detachControllerProvider =
    NotifierProvider<DetachController, DetachState>(DetachController.new);
