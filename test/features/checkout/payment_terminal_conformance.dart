// Contract tests every PaymentTerminal adapter must pass.
//
// Not a test file itself (no `_test` suffix): an adapter's test calls
// [runPaymentTerminalConformance] with a factory, typically over the vendor
// SDK's own fake / sandbox, e.g.
//
//   void main() => runPaymentTerminalConformance(
//     'Acme terminal',
//     () => AcmePaymentTerminal(sdk: FakeAcmeSdk()),
//   );
//
// The kiosk's money safety rests on these rules (see PaymentTerminal):
// `declined` / `error` only when no money moved, `outcomeUnknown` otherwise;
// declared capabilities are real; approvals carry the canonical keys the ERP
// tender mapping reads and never card data.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_transaction.dart';

/// Final statuses of a charge: the stream must end right after one of them.
const _finalStatuses = {
  PaymentTransactionStatus.approved,
  PaymentTransactionStatus.declined,
  PaymentTransactionStatus.error,
  PaymentTransactionStatus.outcomeUnknown,
};

/// Statuses a charge may report before its final one.
const _progressStatuses = {
  PaymentTransactionStatus.waitingForCard,
  PaymentTransactionStatus.processing,
};

/// Keys the backend refuses in `terminal_response` (pos/serializers.py
/// FORBIDDEN_CARD_KEYS) — checked here at every depth.
final _forbiddenCardKey = RegExp(
  r'^(pan|card_?number|cardnum|num_?ashrai|cvv2?|cvc2?|track[_ ]?[12]?'
  r'|pin(_?block)?|expir\w*|tokef)$',
  caseSensitive: false,
);

/// A run of 13–19 digits, not part of a longer number, looks like a full card
/// number (as the backend's `pos/card_approval.py` checks it). Longer ids —
/// Shva's 23-digit transaction UID — are not card numbers.
final _fullPanLike = RegExp(r'(?<!\d)\d{13,19}(?!\d)');

/// Runs the PaymentTerminal contract against [create] (a fresh terminal per
/// test).
///
/// [approves]: whether a charge on this terminal, left alone, is approved (a
/// simulator / sandbox set to approve). When false the approval-dependent
/// checks are skipped and the charge must still end in a final status.
/// [timeout] bounds each charge; adapters over a slow sandbox may raise it.
void runPaymentTerminalConformance(
  String name,
  PaymentTerminal Function() create, {
  bool approves = true,
  Duration timeout = const Duration(seconds: 30),
}) {
  group('PaymentTerminal conformance: $name', () {
    late PaymentTerminal terminal;
    var serial = 0;
    // Unique across runs (a sandbox keeps its journal); base 36 so it never
    // looks like a card number to the card-data check below.
    String nextRef() =>
        'conf-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
        '${serial++}';

    setUp(() => terminal = create());
    tearDown(() => terminal.cancel());

    Future<List<PaymentTransaction>> charge(double amount, String ref) =>
        terminal.charge(amount, reference: ref).toList().timeout(timeout);

    test('a charge ends in exactly one final status, then closes', () async {
      final events = await charge(12.5, nextRef());

      expect(events, isNotEmpty);
      expect(_finalStatuses, contains(events.last.status));
      for (final e in events.take(events.length - 1)) {
        expect(
          _progressStatuses,
          contains(e.status),
          reason: 'only progress before the final status, got ${e.status}',
        );
      }
    });

    test('an approval carries the canonical keys and no card data', () async {
      final ref = nextRef();
      final last = (await charge(12.5, ref)).last;
      if (!approves) {
        expect(last.status, isNot(PaymentTransactionStatus.approved));
        return;
      }
      expect(last.status, PaymentTransactionStatus.approved);
      final response = last.terminalResponse;
      expect(response, isNotNull, reason: 'the ERP needs the approval data');
      expect(response!['approval_number'], isA<String>());
      expect(response['approval_number'] as String, isNotEmpty);
      expect(response['merchant_reference'], ref);
      _expectNoCardData(response);
    });

    test('declared capabilities are honest', () async {
      final caps = terminal.capabilities;
      if (!caps.canLookup) {
        expect(() => terminal.lookup('x'), throwsUnsupportedError);
      }
      if (!caps.canVoid) {
        expect(() => terminal.voidCharge('x'), throwsUnsupportedError);
      }
    });

    test('lookup of an unknown reference reports no charge', () async {
      if (!terminal.capabilities.canLookup) return;
      final result = await terminal.lookup(nextRef()).timeout(timeout);
      expect(result.status, TerminalLookupStatus.notFound);
    });

    test('lookup finds an approved charge by its reference', () async {
      if (!terminal.capabilities.canLookup || !approves) return;
      final ref = nextRef();
      final live = (await charge(20, ref)).last;

      final result = await terminal.lookup(ref).timeout(timeout);
      expect(result.status, TerminalLookupStatus.approved);
      expect(
        result.terminalResponse?['approval_number'],
        live.terminalResponse?['approval_number'],
        reason: 'lookup returns the same approval as the live charge',
      );
      _expectNoCardData(result.terminalResponse!);
    });

    test('a voided charge no longer reads as approved', () async {
      if (!terminal.capabilities.canVoid || !approves) return;
      final ref = nextRef();
      await charge(20, ref);

      expect(await terminal.voidCharge(ref).timeout(timeout), isTrue);
      if (terminal.capabilities.canLookup) {
        final after = await terminal.lookup(ref).timeout(timeout);
        expect(after.status, isNot(TerminalLookupStatus.approved));
        expect(after.isKnown, isTrue);
      }
    });

    test('cancel before authorization never ends approved', () async {
      final ref = nextRef();
      final events = <PaymentTransaction>[];
      final done = Completer<void>();
      terminal
          .charge(9.9, reference: ref)
          .listen(events.add, onDone: done.complete, onError: (_) {});
      await terminal.cancel();
      await done.future.timeout(timeout);

      expect(events, isNotEmpty);
      expect(events.last.status, isNot(PaymentTransactionStatus.approved));
      if (terminal.capabilities.canLookup) {
        final result = await terminal.lookup(ref).timeout(timeout);
        expect(
          result.status,
          isNot(TerminalLookupStatus.approved),
          reason: 'a cancelled charge must not have taken money',
        );
      }
    });
  });
}

void _expectNoCardData(Map<String, dynamic> response) {
  void walk(Object? value, String path) {
    if (value is Map) {
      value.forEach((k, v) {
        expect(
          _forbiddenCardKey.hasMatch('$k'),
          isFalse,
          reason: 'card data key "$path$k" in terminal_response',
        );
        walk(v, '$path$k.');
      });
    } else if (value is Iterable) {
      var i = 0;
      for (final v in value) {
        walk(v, '$path${i++}.');
      }
    } else if (value is String || value is num) {
      expect(
        _fullPanLike.hasMatch('$value'),
        isFalse,
        reason: 'value at "$path" looks like a full card number',
      );
    }
  }

  walk(response, '');
}
