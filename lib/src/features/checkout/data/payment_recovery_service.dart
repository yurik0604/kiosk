import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../transaction/data/transaction_recorder.dart';
import '../../transaction/data/transaction_repository.dart';
import '../../transaction/domain/transaction_enums.dart';
import '../../transaction/domain/txn_record.dart';
import '../../transaction/domain/txn_snapshot.dart';
import '../domain/payment_terminal.dart';
import 'payment_terminal_registry.dart';

final _log = AppLogger.instance;

/// What recovery did with one record.
enum RecoveryResolution {
  /// Terminal reports no charge → recorded as failed (shopper may pay again).
  notCharged,

  /// Charged but the sale never completed → reversed on the terminal.
  voided,

  /// Paid and approved before the restart → the sale stands; completed.
  completed,

  /// Couldn't be resolved automatically → staff must check the terminal.
  reviewRequired,

  /// Terminal unreachable; will be retried on the next run.
  retryLater,

  /// Nothing to do for this record.
  skipped,
}

class RecoverySummary {
  const RecoverySummary(this.byResolution);

  final Map<RecoveryResolution, int> byResolution;

  int get total => byResolution.values.fold(0, (a, b) => a + b);

  @override
  String toString() => byResolution.entries
      .where((e) => e.value > 0)
      .map((e) => '${e.key.name}=${e.value}')
      .join(', ');
}

/// Resolves card charges whose outcome the kiosk lost track of — the
/// "unknown outcome" problem every POS with an external terminal must handle.
///
/// The rule set is fixed and always on; what changes with the terminal is only
/// what can be done automatically ([TerminalCapabilities]):
///
/// | Terminal says          | Sale finished?  | Action                                   |
/// |------------------------|-----------------|------------------------------------------|
/// | no charge / declined   | —               | failed (shopper may pay again)           |
/// | charged                | no (pending)    | void it; if it can't be voided → review  |
/// | unreachable            | —               | retry next run, then review after 3      |
/// | can't be asked         | —               | review (never assumed either way)        |
///
/// A record already `approved` in the kiosk is a finished payment: the sale
/// stands (it may already be in the ERP) and is completed, not voided.
///
/// Nothing is ever silently ignored: an outcome that can't be established ends
/// as `reviewRequired` with a reason staff can act on.
class PaymentRecoveryService {
  PaymentRecoveryService({
    required TransactionRepository repository,
    required TransactionRecorder recorder,
    required PaymentTerminal Function() terminal,
    Future<void> Function()? terminalReady,
    DateTime Function()? clock,
  }) : _repo = repository,
       _recorder = recorder,
       _terminal = terminal,
       _terminalReady = terminalReady ?? _alwaysReady,
       _now = clock ?? DateTime.now;

  static Future<void> _alwaysReady() async {}

  final TransactionRepository _repo;
  final TransactionRecorder _recorder;
  final PaymentTerminal Function() _terminal;

  /// Completes once the kiosk's payment config is known, so startup recovery
  /// asks the configured terminal — not the placeholder used before the kiosk
  /// loads, which can't report anything and would send every record to staff.
  final Future<void> Function() _terminalReady;
  final DateTime Function() _now;

  /// Terminal checks that may fail (unreachable) before a record goes to staff.
  static const int maxUnreachableAttempts = 3;

  /// How long one terminal lookup / void may take.
  static const Duration terminalTimeout = Duration(seconds: 15);

  Completer<void>? _running;

  /// Completes when no startup recovery is running. A new charge waits for it,
  /// so recovery and a live sale never talk to the terminal at the same time.
  Future<void> whenIdle() => _running?.future ?? Future<void>.value();

  /// Whether staff can ask the terminal about a past charge.
  bool get canLookup => _terminal().capabilities.canLookup;

  /// In-session check after an unknown outcome: asks the terminal, writes
  /// nothing (the checkout records the result it acts on).
  Future<TerminalLookupResult> verify(String reference) async {
    final terminal = _terminal();
    if (!terminal.capabilities.canLookup) {
      return const TerminalLookupResult.unavailable(
        'terminal cannot report past charges',
      );
    }
    try {
      return await terminal.lookup(reference).timeout(terminalTimeout);
    } catch (e) {
      _log.w('Payment recovery: lookup of $reference failed: $e');
      return TerminalLookupResult.unavailable('$e');
    }
  }

  /// Startup: resolves records a previous run left mid-payment. Only records
  /// created before [before] (the app start) are touched.
  Future<RecoverySummary> recoverInterrupted({required DateTime before}) async {
    if (_running != null) {
      await _running!.future;
      return const RecoverySummary({});
    }
    final running = _running = Completer<void>();
    final counts = <RecoveryResolution, int>{};
    void count(RecoveryResolution r) => counts[r] = (counts[r] ?? 0) + 1;
    try {
      for (final record in _repo.interruptedPayments(
        TxnStatus.approved,
        before,
      )) {
        count(_completeApproved(record));
      }
      final pending = _repo.interruptedPayments(TxnStatus.pending, before);
      if (pending.isNotEmpty) await _terminalReady();
      for (final record in pending) {
        count(await _resolvePending(record));
      }
      final summary = RecoverySummary(counts);
      if (summary.total > 0) {
        _log.w('Payment recovery after restart: $summary');
      }
      return summary;
    } catch (e, st) {
      _log.e('Payment recovery failed', error: e, stackTrace: st);
      return RecoverySummary(counts);
    } finally {
      _running = null;
      running.complete();
    }
  }

  /// Staff action ("Check with terminal") for one pending or review record.
  Future<RecoveryResolution> resolve(String uuid) async {
    await whenIdle();
    final record = _repo.findByUuid(uuid);
    if (record == null) return RecoveryResolution.skipped;
    switch (record.status) {
      case TxnStatus.pending:
      case TxnStatus.reviewRequired:
        return _resolvePending(record, staffInitiated: true);
      case TxnStatus.approved:
      case TxnStatus.completed:
      case TxnStatus.declined:
      case TxnStatus.failed:
      case TxnStatus.voided:
      case TxnStatus.refunded:
        return RecoveryResolution.skipped;
    }
  }

  // --- Internals -------------------------------------------------------------

  /// A charge approved and recorded before the restart: the payment is done
  /// (and may already be posted to the ERP), so the sale stands. Only the
  /// receipt / tag-deactivation steps were lost — flagged in the reason.
  RecoveryResolution _completeApproved(TxnRecord record) {
    final now = _now();
    final completed = _recorder.finalize(
      uuid: record.uuid,
      now: now,
      receipt: const TxnReceiptSnapshot(),
    );
    if (completed == null) return RecoveryResolution.skipped;
    final fresh = _repo.findByUuid(record.uuid);
    if (fresh != null) {
      const note =
          'Completed by recovery after a restart: the receipt was '
          'not delivered and RFID tags may still be active.';
      fresh.statusReason = fresh.statusReason == null
          ? note
          : '${fresh.statusReason} · $note';
      _repo.put(fresh);
    }
    return RecoveryResolution.completed;
  }

  Future<RecoveryResolution> _resolvePending(
    TxnRecord record, {
    bool staffInitiated = false,
  }) async {
    final uuid = record.uuid;
    final reference = record.terminalReference;
    final terminal = _terminal();
    final now = _now();

    if (reference == null) {
      // Recorded before references existed: nothing to ask the terminal about.
      _recorder.markReviewRequired(
        uuid: uuid,
        now: now,
        reason:
            'Payment interrupted; no terminal reference was recorded. '
            'Check the terminal report around ${record.createdAt}.',
      );
      return RecoveryResolution.reviewRequired;
    }

    if (!terminal.capabilities.canLookup) {
      _recorder.markReviewRequired(
        uuid: uuid,
        now: now,
        reason:
            'Payment interrupted and this terminal cannot report past '
            'charges. Check its transaction report for reference $reference '
            '(${record.grandTotal.toStringAsFixed(2)}).',
      );
      return RecoveryResolution.reviewRequired;
    }

    final result = await verify(reference);
    switch (result.status) {
      case TerminalLookupStatus.declined:
      case TerminalLookupStatus.notFound:
        _recorder.markFailed(
          uuid: uuid,
          now: _now(),
          reason:
              'Recovery: the terminal reports no charge '
              '(${result.status.name}).',
        );
        return RecoveryResolution.notCharged;

      case TerminalLookupStatus.unavailable:
        if (staffInitiated) return RecoveryResolution.retryLater;
        final attempts = _recorder.noteRecoveryAttempt(uuid, _now());
        if (attempts >= maxUnreachableAttempts) {
          _recorder.markReviewRequired(
            uuid: uuid,
            now: _now(),
            reason:
                'Payment interrupted and the terminal could not be reached '
                'after $attempts checks. Check its report for reference '
                '$reference.',
          );
          return RecoveryResolution.reviewRequired;
        }
        return RecoveryResolution.retryLater;

      case TerminalLookupStatus.approved:
        return _reverseUnfinishedCharge(record, reference, result);
    }
  }

  /// The card was charged but the kiosk never completed the sale (no receipt,
  /// no recorded approval): reverse it. If the terminal can't, staff refund it.
  Future<RecoveryResolution> _reverseUnfinishedCharge(
    TxnRecord record,
    String reference,
    TerminalLookupResult result,
  ) async {
    final terminal = _terminal();
    final approvalJson = jsonEncode(result.terminalResponse ?? const {});
    TxnPaymentSnapshot payment({
      required bool approved,
      required String note,
    }) => TxnPaymentSnapshot(
      method: TxnPaymentMethod.creditCard,
      amount: record.grandTotal,
      currencyCode: record.currencyCode,
      approved: approved,
      resultReason: note,
      terminalResponseJson: approvalJson,
    );

    var voided = false;
    String? voidError;
    if (terminal.capabilities.canVoid) {
      try {
        voided = await terminal.voidCharge(reference).timeout(terminalTimeout);
        if (!voided) voidError = 'terminal refused the void';
      } catch (e) {
        voidError = '$e';
      }
    }

    if (voided) {
      _recorder.markVoided(
        uuid: record.uuid,
        now: _now(),
        reason:
            'Recovery: the card was charged but the sale never completed; '
            'the charge was voided on the terminal.',
        payments: [payment(approved: false, note: 'voided by recovery')],
      );
      return RecoveryResolution.voided;
    }

    _recorder.markReviewRequired(
      uuid: record.uuid,
      now: _now(),
      reason:
          'The card was charged (reference $reference, '
          '${record.grandTotal.toStringAsFixed(2)}) but the sale never '
          'completed. Refund or void it on the terminal'
          '${voidError == null ? ' (this terminal cannot void)' : ' ($voidError)'}.',
      payments: [payment(approved: true, note: 'charged; sale not completed')],
    );
    return RecoveryResolution.reviewRequired;
  }
}

final paymentRecoveryServiceProvider = Provider<PaymentRecoveryService>((ref) {
  return PaymentRecoveryService(
    repository: ref.watch(transactionRepositoryProvider),
    recorder: ref.watch(transactionRecorderProvider),
    terminal: () => ref.read(paymentTerminalProvider),
    terminalReady: () => _whenTerminalResolved(ref),
  );
});

/// Completes once the payment terminal selection leaves `pending` (the kiosk
/// and its payment config have loaded).
Future<void> _whenTerminalResolved(Ref ref) {
  if (ref.read(paymentTerminalSelectionProvider).isResolved) {
    return Future<void>.value();
  }
  final resolved = Completer<void>();
  late final ProviderSubscription<PaymentTerminalSelection> sub;
  sub = ref.listen(paymentTerminalSelectionProvider, (_, next) {
    if (next.isResolved && !resolved.isCompleted) {
      resolved.complete();
      sub.close();
    }
  });
  return resolved.future;
}
