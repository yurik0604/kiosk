import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/checkout/data/payment_process_controller.dart';
import 'package:kiosk/src/features/checkout/data/payment_recovery_service.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/simulated_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_plan.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_transaction.dart';
import 'package:kiosk/src/features/transaction/data/transaction_recorder.dart';
import 'package:kiosk/src/features/transaction/data/transaction_repository.dart';
import 'package:kiosk/src/features/transaction/domain/transaction_enums.dart';
import 'package:kiosk/src/features/transaction/domain/txn_snapshot.dart';

import '../transaction/transaction_test_store.dart';

/// Scriptable terminal: [lookups] answers lookup by reference (missing →
/// notFound); [lookupThrows] simulates an unreachable terminal; [voidResult]
/// is what a void returns.
class FakeTerminal implements PaymentTerminal {
  FakeTerminal({
    this.capabilities = const TerminalCapabilities(
      canLookup: true,
      canVoid: true,
    ),
  });

  @override
  TerminalCapabilities capabilities;

  final Map<String, TerminalLookupResult> lookups = {};
  bool lookupThrows = false;
  bool voidResult = true;
  final List<String> voided = [];
  final List<String> looked = [];

  /// Events a charge emits (then the stream closes).
  List<PaymentTransaction> chargeScript = const [];
  Object? chargeError;

  /// The plan of the last charge.
  PaymentPlan? lastPlan;

  @override
  Stream<PaymentTransaction> charge(
    double amount, {
    required String reference,
    PaymentPlan plan = PaymentPlan.single,
  }) {
    lastPlan = plan;
    final c = StreamController<PaymentTransaction>();
    scheduleMicrotask(() {
      for (final e in chargeScript) {
        c.add(e);
      }
      if (chargeError != null) c.addError(chargeError!);
      c.close();
    });
    return c.stream;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<TerminalHealth> checkHealth() async => TerminalHealth.online;

  @override
  Future<void> cancel() async {}

  @override
  Future<TerminalLookupResult> lookup(String reference) async {
    looked.add(reference);
    if (lookupThrows) throw const SocketExceptionLike();
    return lookups[reference] ??
        const TerminalLookupResult(TerminalLookupStatus.notFound);
  }

  @override
  Future<bool> voidCharge(String reference) async {
    voided.add(reference);
    return voidResult;
  }
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
  @override
  String toString() => 'terminal unreachable';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late void Function() dispose;
  late TransactionRecorder recorder;
  late TransactionRepository repo;
  late FakeTerminal terminal;

  final t0 = DateTime(2026, 8, 2, 10);
  final boot = DateTime(2026, 8, 2, 12);

  setUp(() async {
    final test = await openTestObjectBox('payment_recovery');
    dispose = test.dispose;
    terminal = FakeTerminal();
    container = ProviderContainer(
      overrides: [
        objectBoxProvider.overrideWithValue(test.box),
        paymentTerminalSelectionProvider.overrideWithValue(
          PaymentTerminalSelection.ready('fake', terminal),
        ),
      ],
    );
    recorder = container.read(transactionRecorderProvider);
    repo = container.read(transactionRepositoryProvider);
  });

  tearDown(() {
    container.dispose();
    dispose();
  });

  PaymentRecoveryService service() =>
      container.read(paymentRecoveryServiceProvider);

  String pendingSale({DateTime? at}) => recorder.begin(
    context: const TxnContextSnapshot(kioskSlug: 'kiosk5', currencyCode: 'ILS'),
    lines: const [TxnLineSnapshot(unitPrice: 50, lineTotal: 50)],
    totals: const TxnTotalsSnapshot(subtotal: 50, grandTotal: 50),
    sessionStartedAt: at ?? t0,
    now: at ?? t0,
  );

  const charged = TerminalLookupResult(
    TerminalLookupStatus.approved,
    terminalResponse: {'approval_number': '0123456'},
  );

  group('startup recovery', () {
    test('the record carries its uuid as the terminal reference', () {
      final uuid = pendingSale();
      expect(repo.findByUuid(uuid)!.terminalReference, uuid);
    });

    test('waits for the kiosk terminal config before asking it', () async {
      final uuid = pendingSale();
      final ready = Completer<void>();
      final svc = PaymentRecoveryService(
        repository: repo,
        recorder: recorder,
        terminal: () => terminal,
        terminalReady: () => ready.future,
      );
      final run = svc.recoverInterrupted(before: boot);
      var idle = false;
      unawaited(svc.whenIdle().then((_) => idle = true));
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(terminal.looked, isEmpty, reason: 'the config is not known yet');
      expect(idle, isFalse, reason: 'a new charge waits for recovery');

      ready.complete();
      final summary = await run;
      expect(terminal.looked, [uuid]);
      expect(summary.byResolution[RecoveryResolution.notCharged], 1);
      await Future<void>.delayed(Duration.zero);
      expect(idle, isTrue);
    });

    test('nothing pending: recovery does not wait for the config', () async {
      final svc = PaymentRecoveryService(
        repository: repo,
        recorder: recorder,
        terminal: () => terminal,
        terminalReady: () => Completer<void>().future, // never
      );
      final summary = await svc
          .recoverInterrupted(before: boot)
          .timeout(const Duration(seconds: 1));
      expect(summary.total, 0);
    });

    test('terminal reports no charge → failed', () async {
      final uuid = pendingSale();
      final summary = await service().recoverInterrupted(before: boot);
      expect(summary.byResolution[RecoveryResolution.notCharged], 1);
      final rec = repo.findByUuid(uuid)!;
      expect(rec.status, TxnStatus.failed);
      expect(rec.statusReason, contains('no charge'));
      expect(terminal.looked, [uuid]);
    });

    test(
      'charged but the sale never completed → voided on the terminal',
      () async {
        final uuid = pendingSale();
        terminal.lookups[uuid] = charged;

        await service().recoverInterrupted(before: boot);

        expect(terminal.voided, [uuid]);
        final rec = repo.findByUuid(uuid)!;
        expect(rec.status, TxnStatus.voided);
        expect(rec.amountTendered, 0);
        expect(rec.payments.single.approved, isFalse);
        expect(rec.payments.single.terminalResponseJson, contains('0123456'));
      },
    );

    test(
      'charged and the terminal cannot void → staff review, never ignored',
      () async {
        terminal.capabilities = const TerminalCapabilities(
          canLookup: true,
          canVoid: false,
        );
        final uuid = pendingSale();
        terminal.lookups[uuid] = charged;

        final summary = await service().recoverInterrupted(before: boot);

        expect(summary.byResolution[RecoveryResolution.reviewRequired], 1);
        expect(terminal.voided, isEmpty);
        final rec = repo.findByUuid(uuid)!;
        expect(rec.status, TxnStatus.reviewRequired);
        expect(rec.statusReason, contains('cannot void'));
        expect(rec.payments.single.approved, isTrue);
      },
    );

    test('void refused by the terminal → staff review', () async {
      final uuid = pendingSale();
      terminal.lookups[uuid] = charged;
      terminal.voidResult = false;

      await service().recoverInterrupted(before: boot);

      final rec = repo.findByUuid(uuid)!;
      expect(rec.status, TxnStatus.reviewRequired);
      expect(rec.statusReason, contains('refused'));
    });

    test('terminal without lookup → staff review with the reference', () async {
      terminal.capabilities = TerminalCapabilities.none;
      final uuid = pendingSale();

      await service().recoverInterrupted(before: boot);

      final rec = repo.findByUuid(uuid)!;
      expect(rec.status, TxnStatus.reviewRequired);
      expect(rec.statusReason, contains(uuid));
      expect(terminal.looked, isEmpty);
    });

    test(
      'unreachable terminal: retried on later runs, then staff review',
      () async {
        terminal.lookupThrows = true;
        final uuid = pendingSale();

        for (
          var run = 1;
          run < PaymentRecoveryService.maxUnreachableAttempts;
          run++
        ) {
          final s = await service().recoverInterrupted(before: boot);
          expect(s.byResolution[RecoveryResolution.retryLater], 1);
          expect(repo.findByUuid(uuid)!.status, TxnStatus.pending);
        }
        await service().recoverInterrupted(before: boot);
        final rec = repo.findByUuid(uuid)!;
        expect(rec.status, TxnStatus.reviewRequired);
        expect(
          rec.recoveryAttempts,
          PaymentRecoveryService.maxUnreachableAttempts,
        );
      },
    );

    test(
      'an approved-but-unfinished sale stands: completed, not voided',
      () async {
        final uuid = pendingSale();
        recorder.markApproved(
          uuid: uuid,
          now: t0,
          payments: const [TxnPaymentSnapshot(amount: 50, approved: true)],
        );

        final summary = await service().recoverInterrupted(before: boot);

        expect(summary.byResolution[RecoveryResolution.completed], 1);
        expect(terminal.voided, isEmpty);
        final rec = repo.findByUuid(uuid)!;
        expect(rec.status, TxnStatus.completed);
        expect(rec.statusReason, contains('receipt was not delivered'));
        expect(repo.outboxFor(uuid, SyncDestination.beServer), isNotNull);
      },
    );

    test('sales started in this run are never touched', () async {
      final uuid = pendingSale(at: boot.add(const Duration(minutes: 1)));
      final summary = await service().recoverInterrupted(before: boot);
      expect(summary.total, 0);
      expect(repo.findByUuid(uuid)!.status, TxnStatus.pending);
    });

    test('staff "Check with terminal" resolves a review record', () async {
      terminal.capabilities = TerminalCapabilities.none;
      final uuid = pendingSale();
      await service().recoverInterrupted(before: boot);
      expect(repo.findByUuid(uuid)!.status, TxnStatus.reviewRequired);

      // Terminal later replaced by one that can look up: staff re-check.
      terminal.capabilities = const TerminalCapabilities(
        canLookup: true,
        canVoid: true,
      );
      terminal.lookups[uuid] = charged;
      final r = await service().resolve(uuid);

      expect(r, RecoveryResolution.voided);
      expect(repo.findByUuid(uuid)!.status, TxnStatus.voided);
    });
  });

  group('payment plan', () {
    Future<void> chargeWith(PaymentPlan plan) async {
      await container
          .read(paymentProcessControllerProvider.notifier)
          .chargeCard(50, reference: 'ref-plan', plan: plan);
      await pumpEventQueue();
    }

    test('reaches a terminal that can split payments', () async {
      terminal.capabilities = const TerminalCapabilities(
        canLookup: true,
        canVoid: true,
        canSplitPayments: true,
      );
      await chargeWith(PaymentPlan.credit(6));
      expect(terminal.lastPlan, PaymentPlan.credit(6));
    });

    test('a terminal that can\'t split charges one payment', () async {
      await chargeWith(PaymentPlan.installments(3));
      expect(terminal.lastPlan, PaymentPlan.single);
    });
  });

  group('unknown outcome during checkout', () {
    Future<PaymentTransaction> chargeAndSettle(String reference) async {
      final controller = container.read(
        paymentProcessControllerProvider.notifier,
      );
      final done = Completer<PaymentTransaction>();
      final sub = container.listen<PaymentTransaction>(
        paymentProcessControllerProvider,
        (_, next) {
          if (!done.isCompleted &&
              (next.isApproved || next.isFailed || next.needsAttention)) {
            done.complete(next);
          }
        },
      );
      await controller.chargeCard(50, reference: reference);
      final result = await done.future.timeout(const Duration(seconds: 5));
      sub.close();
      return result;
    }

    const unknown = PaymentTransaction(
      status: PaymentTransactionStatus.outcomeUnknown,
      amount: 50,
      message: 'connection lost',
    );

    test(
      'charged after all → continues as approved with the approval data',
      () async {
        terminal.chargeScript = [unknown];
        terminal.lookups['ref-1'] = charged;
        final result = await chargeAndSettle('ref-1');
        expect(result.status, PaymentTransactionStatus.approved);
        expect(result.terminalResponse, {'approval_number': '0123456'});
      },
    );

    test('not charged → declined, so the shopper may retry', () async {
      terminal.chargeScript = [unknown];
      final result = await chargeAndSettle('ref-2');
      expect(result.status, PaymentTransactionStatus.declined);
    });

    test('still unknown → needsAttention (no retry offered)', () async {
      terminal.chargeScript = [unknown];
      terminal.lookupThrows = true;
      final result = await chargeAndSettle('ref-3');
      expect(result.status, PaymentTransactionStatus.needsAttention);
    });

    test('a stream that ends without a result is treated as unknown', () async {
      terminal.chargeScript = const [
        PaymentTransaction(status: PaymentTransactionStatus.processing),
      ];
      terminal.lookups['ref-4'] = charged;
      final result = await chargeAndSettle('ref-4');
      expect(result.status, PaymentTransactionStatus.approved);
      expect(terminal.looked, ['ref-4']);
    });

    test('a terminal stream error is treated as unknown', () async {
      terminal.chargeScript = const [
        PaymentTransaction(status: PaymentTransactionStatus.processing),
      ];
      terminal.chargeError = const SocketExceptionLike();
      final result = await chargeAndSettle('ref-5');
      expect(
        result.status,
        PaymentTransactionStatus.declined,
        reason: 'lookup → notFound',
      );
      expect(terminal.looked, ['ref-5']);
    });

    test('a definitive decline is NOT re-checked with the terminal', () async {
      terminal.chargeScript = const [
        PaymentTransaction(status: PaymentTransactionStatus.declined),
      ];
      final result = await chargeAndSettle('ref-6');
      expect(result.status, PaymentTransactionStatus.declined);
      expect(terminal.looked, isEmpty);
    });
  });

  test(
    'simulator: a lost result is recoverable through lookup and void',
    () async {
      final sim = SimulatedPaymentTerminal(
        loseResultAfterCharge: true,
        cardDelay: Duration.zero,
        authDelay: Duration.zero,
      );
      final events = await sim.charge(10, reference: 'sim-1').toList();
      expect(events.last.status, PaymentTransactionStatus.outcomeUnknown);
      final found = await sim.lookup('sim-1');
      expect(found.status, TerminalLookupStatus.approved);
      expect(await sim.voidCharge('sim-1'), isTrue);
      expect((await sim.lookup('sim-1')).status, TerminalLookupStatus.notFound);
    },
  );
}
