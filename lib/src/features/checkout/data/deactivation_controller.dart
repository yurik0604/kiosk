import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../rfid/domain/deactivation_config.dart';
import '../../rfid/domain/tag_write_result.dart';
import '../../session/data/session_controller.dart';

/// Where the post-payment tag-deactivation pass currently is.
enum DeactivationPhase {
  /// Not started (or not applicable for this kiosk/basket).
  idle,

  /// Writes are in flight — items must stay put; the exit gate is still armed.
  running,

  /// Every tag deactivated — safe to remove the items.
  done,

  /// Some tags could not be deactivated — surface to staff; items still held.
  partial,

  /// The deactivation couldn't run at all (reader offline / unsupported). The
  /// sale still completed; staff must deactivate manually.
  failed,
}

class DeactivationState {
  const DeactivationState({
    this.phase = DeactivationPhase.idle,
    this.total = 0,
    this.results = const [],
    this.error,
  });

  final DeactivationPhase phase;

  /// Number of tags the pass is attempting to deactivate.
  final int total;

  /// Per-EPC outcomes (populated once the pass returns).
  final List<TagWriteResult> results;

  /// Set when [DeactivationPhase.failed]: why the pass couldn't run.
  final String? error;

  int get succeeded => results.where((r) => r.ok).length;
  int get failedCount => results.where((r) => !r.ok).length;

  /// EPCs that were NOT deactivated (for the "please hand these to staff" list).
  List<String> get failedEpcs =>
      results.where((r) => !r.ok).map((r) => r.epc).toList();

  /// True while the customer must keep the items in place (running or blocked).
  bool get holdItems =>
      phase == DeactivationPhase.running ||
      phase == DeactivationPhase.partial ||
      phase == DeactivationPhase.failed;

  DeactivationState copyWith({
    DeactivationPhase? phase,
    int? total,
    List<TagWriteResult>? results,
    String? error,
  }) => DeactivationState(
    phase: phase ?? this.phase,
    total: total ?? this.total,
    results: results ?? this.results,
    error: error ?? this.error,
  );
}

/// Drives the post-payment "deactivate paid tags" pipeline step.
///
/// Kicked off once payment is confirmed and the sale finalized. It reads the
/// kiosk's [DeactivationConfig], collects the basket's EPCs, and writes the
/// configured marker into each tag via the RFID reader — holding the items on
/// screen until the writes finish. Only [DeactivationMethod.maskEpc] is wired
/// today; other methods report [DeactivationPhase.failed] with a clear reason.
class DeactivationController extends Notifier<DeactivationState> {
  @override
  DeactivationState build() => const DeactivationState();

  /// The kiosk's configured deactivation settings (disabled when unset).
  DeactivationConfig get _config =>
      ref.read(kioskControllerProvider).kiosk?.rfidConfig.deactivation ??
      DeactivationConfig.disabled;

  /// Whether this kiosk should run a deactivation step for the current basket.
  /// False when the method is disabled/unimplemented or the basket has no
  /// tag-backed lines.
  bool get isApplicable {
    final config = _config;
    final epcs = _basketEpcs();
    final applicable = config.isActive && epcs.isNotEmpty;
    // Diagnostic: makes it obvious in logs why the deactivation step did or
    // didn't fire (method disabled, invalid mask word, or no tag-backed lines).
    AppLogger.instance.i(
      'Deactivation gate: applicable=$applicable '
      '(method=${config.method.id}, maskWord="${config.maskWord}", '
      'active=${config.isActive}, basketEpcs=${epcs.length})',
    );
    return applicable;
  }

  /// Non-null EPCs of the current basket (manual lines like bags have none).
  List<String> _basketEpcs() => ref
      .read(sessionControllerProvider)
      .items
      .map((i) => i.epc)
      .whereType<String>()
      .toList();

  /// Run the deactivation pass. Safe to call unconditionally: it no-ops to
  /// [DeactivationPhase.done] when nothing needs deactivating. Returns when the
  /// pass has settled (done / partial / failed).
  Future<void> run() async {
    final config = _config;
    final epcs = _basketEpcs();

    if (!config.isActive || epcs.isEmpty) {
      // Nothing to do — treat as done so the flow proceeds without a hold.
      state = const DeactivationState(phase: DeactivationPhase.done);
      return;
    }

    state = DeactivationState(
      phase: DeactivationPhase.running,
      total: epcs.length,
    );

    // Only the maskEpc method is implemented natively today; others are gated
    // out by [DeactivationConfig.isActive], so this switch is future-proofing.
    switch (config.method) {
      case DeactivationMethod.maskEpc:
        await _runMaskEpc(config, epcs);
      case DeactivationMethod.none:
      case DeactivationMethod.easBit:
      case DeactivationMethod.kill:
        state = state.copyWith(
          phase: DeactivationPhase.failed,
          error: 'Deactivation method "${config.method.id}" not supported',
        );
    }
  }

  Future<void> _runMaskEpc(DeactivationConfig config, List<String> epcs) async {
    try {
      final results = await ref
          .read(rfidReaderControllerProvider.notifier)
          .writeEpcs(
            epcs,
            hexWord: config.maskWord,
            wordPointer: config.wordPointer,
          );
      final allOk = results.isNotEmpty && results.every((r) => r.ok);
      state = state.copyWith(
        phase: allOk ? DeactivationPhase.done : DeactivationPhase.partial,
        results: results,
      );
      if (!allOk) {
        AppLogger.instance.w(
          'Deactivation partial: ${state.failedCount}/${epcs.length} failed '
          '(${state.failedEpcs.join(", ")})',
        );
      }
    } catch (e, st) {
      AppLogger.instance.e('Deactivation failed', error: e, stackTrace: st);
      state = state.copyWith(
        phase: DeactivationPhase.failed,
        error: e.toString(),
      );
    }
  }

  /// Retry only the tags that failed last time (staff pressed "try again").
  Future<void> retryFailed() async {
    final failed = state.failedEpcs;
    if (failed.isEmpty) {
      state = state.copyWith(phase: DeactivationPhase.done);
      return;
    }
    final config = _config;
    state = state.copyWith(
      phase: DeactivationPhase.running,
      total: failed.length,
    );
    await _runMaskEpc(config, failed);
  }

  /// Reset back to idle (when a new session starts).
  void reset() => state = const DeactivationState();
}

final deactivationControllerProvider =
    NotifierProvider<DeactivationController, DeactivationState>(
      DeactivationController.new,
    );
