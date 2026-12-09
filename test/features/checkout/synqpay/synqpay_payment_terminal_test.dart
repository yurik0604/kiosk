import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/payment_terminal_registry.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_approval.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_client.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_payment_terminal.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_settings.dart';
import 'package:kiosk/src/features/checkout/domain/payment_plan.dart';
import 'package:kiosk/src/features/checkout/domain/payment_terminal.dart';
import 'package:kiosk/src/features/checkout/domain/payment_transaction.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';

import 'fake_synqpay_device.dart';

const _settings = SynqpaySettings(host: '192.168.68.57', apiKey: '1234abcd');

void main() {
  late FakeSynqpayDevice device;
  late SynqpayPaymentTerminal terminal;

  setUp(() {
    device = FakeSynqpayDevice();
    terminal = SynqpayPaymentTerminal(
      settings: _settings,
      client: SynqpayClient(device),
      pollInterval: const Duration(milliseconds: 5),
      idleWait: const Duration(milliseconds: 200),
    );
  });

  Future<List<PaymentTransaction>> charge(double amount, String ref) =>
      terminal.charge(amount, reference: ref).toList();

  group('charge', () {
    test('sends a SALE in agorot under the kiosk reference', () async {
      final events = await charge(12.5, 'ref-1');

      expect(events.first.status, PaymentTransactionStatus.waitingForCard);
      expect(
        events.map((e) => e.status),
        contains(PaymentTransactionStatus.processing),
      );
      expect(events.last.status, PaymentTransactionStatus.approved);
      expect(device.journal['ref-1']!['amount'], 1250);
      expect(device.journal['ref-1']!['currency'], 376);
      expect(device.endpoint!.apiKey, '1234abcd');
      expect(device.endpoint!.tls, isTrue);
    });

    test('one payment sends no credit terms (the REGULAR default)', () async {
      final last = (await charge(10, 'ref-p1')).last;

      expect(device.journal['ref-p1']!['creditTerms'], 'REGULAR');
      expect(last.terminalResponse!['installments'], 1);
      expect(last.terminalResponse!['credit_type'], '1');
      expect(SynqpayPaymentTerminal.creditTerms(PaymentPlan.single), isEmpty);
    });

    test('interest-free payments go as INSTALLMENTS, counted after the '
        'first', () async {
      expect(SynqpayPaymentTerminal.creditTerms(PaymentPlan.installments(3)), {
        'creditTerms': 'INSTALLMENTS',
        'noOtherInstallmentPayments': 2,
      });

      final last =
          (await terminal
                  .charge(
                    100,
                    reference: 'ref-p2',
                    plan: PaymentPlan.installments(3),
                  )
                  .toList())
              .last;

      expect(last.status, PaymentTransactionStatus.approved);
      final approval = last.terminalResponse!;
      expect(approval['credit_type'], '8');
      expect(approval['credit_terms'], 'INSTALLMENTS');
      expect(approval['installments'], 3);
      // ₪100 / 3: the odd agora goes on the first payment.
      expect(approval['first_payment'], 33.34);
      expect(approval['fixed_payment'], 33.33);
    });

    test('credit payments go as CREDIT with the total count', () async {
      expect(SynqpayPaymentTerminal.creditTerms(PaymentPlan.credit(12)), {
        'creditTerms': 'CREDIT',
        'noCreditPayments': 12,
      });

      final last =
          (await terminal
                  .charge(
                    600,
                    reference: 'ref-p3',
                    plan: PaymentPlan.credit(12),
                  )
                  .toList())
              .last;

      expect(last.status, PaymentTransactionStatus.approved);
      expect(last.terminalResponse!['credit_type'], '6');
      expect(last.terminalResponse!['installments'], 12);
      expect(terminal.capabilities.canSplitPayments, isTrue);
    });

    test('a host decline is declined with the card company message', () async {
      device.nextSale = FakeSaleOutcome.decline;
      final last = (await charge(10, 'ref-2')).last;

      expect(last.status, PaymentTransactionStatus.declined);
      expect(last.message, 'סירוב בחברת האשראי');
    });

    test('no card in time is a definitive error (nothing charged)', () async {
      device.nextSale = FakeSaleOutcome.timeout;
      final last = (await charge(10, 'ref-3')).last;

      expect(last.status, PaymentTransactionStatus.error);
    });

    test('a lost connection after the request is an unknown outcome', () async {
      device.nextSale = FakeSaleOutcome.chargeThenDropConnection;
      final last = (await charge(10, 'ref-4')).last;

      expect(last.status, PaymentTransactionStatus.outcomeUnknown);
      // …which lookup resolves: the card was charged.
      device.nextSale = FakeSaleOutcome.approve;
      final found = await terminal.lookup('ref-4');
      expect(found.status, TerminalLookupStatus.approved);
      expect(found.terminalResponse!['approval_number'], '0792200');
    });

    test('a general error without a status is an unknown outcome', () async {
      device.nextSale = FakeSaleOutcome.generalError;
      final last = (await charge(10, 'ref-5')).last;

      expect(last.status, PaymentTransactionStatus.outcomeUnknown);
    });

    test('an unreachable terminal is a definitive error', () async {
      device.reachable = false;
      final last = (await charge(10, 'ref-6')).last;

      expect(last.status, PaymentTransactionStatus.error);
      expect(device.journal, isEmpty);
    });

    test(
      'a reference the terminal already has is looked up, not retried',
      () async {
        await charge(10, 'ref-7');
        final again = (await charge(10, 'ref-7')).last;

        expect(again.status, PaymentTransactionStatus.outcomeUnknown);
      },
    );

    test('cancel while waiting for the card ends the charge unpaid', () async {
      device.cardDelay = const Duration(seconds: 30);
      final events = <PaymentTransaction>[];
      final done = terminal
          .charge(10, reference: 'ref-8')
          .listen(events.add)
          .asFuture<void>();
      // Let the request reach the terminal.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await terminal.cancel();
      await done;

      expect(device.methods, contains('cancel'));
      expect(events.last.status, PaymentTransactionStatus.error);
      expect(events.last.message, 'cancelled');
      expect(events.last.isCancelled, isTrue);
      expect(
        (await terminal.lookup('ref-8')).status,
        TerminalLookupStatus.declined,
      );
    });
  });

  group('lookup and void', () {
    test('an unknown reference is not found', () async {
      expect(
        (await terminal.lookup('nope')).status,
        TerminalLookupStatus.notFound,
      );
    });

    test('void reverses an approved charge, once', () async {
      await charge(20, 'ref-9');

      expect(await terminal.voidCharge('ref-9'), isTrue);
      expect(device.journal['ref-9']!['transactionStatus'], 'VOIDED');
      // A retry (its first answer lost) still reports the charge reversed.
      expect(await terminal.voidCharge('ref-9'), isTrue);
      expect(
        (await terminal.lookup('ref-9')).status,
        TerminalLookupStatus.declined,
      );
    });

    test('a declined charge cannot be voided', () async {
      device.nextSale = FakeSaleOutcome.decline;
      await charge(20, 'ref-10');

      expect(await terminal.voidCharge('ref-10'), isFalse);
    });

    test(
      'lookup while unreachable is unavailable (outcome still unknown)',
      () async {
        device.reachable = false;
        final result = await terminal.lookup('ref-11');

        expect(result.status, TerminalLookupStatus.unavailable);
        expect(result.isKnown, isFalse);
      },
    );
  });

  group('approval', () {
    test('maps Synqpay fields to the canonical keys', () async {
      final last = (await charge(12.5, 'ref-12')).last;
      final r = last.terminalResponse!;

      expect(r['approval_number'], '0792200');
      expect(r['voucher_number'], '01001001');
      expect(r['masked_pan'], '458008XXXXXX3303');
      expect(r['brand_name'], 'ויזה');
      expect(r['issuer_code'], '2');
      expect(r['acquirer_code'], '7');
      expect(r['credit_type'], '1');
      expect(r['installments'], 1);
      expect(r['terminal_number'], '0881198');
      expect(r['merchant_reference'], 'ref-12');
      expect(r['transaction_id'], r['shva_uid']);
      expect(r['rrn'], '957179218');
      expect(r['amount'], 12.5);
      expect(r, isNot(contains('merchantReceipt')));
      expect((r['cardholder_receipt'] as List).map((f) => (f as Map)['id']), [
        'POS_NUM',
        'UID',
        'CARD_NUMBER',
        'VERIFIED_BY_PIN',
      ]);
    });

    test('installments report the payment count and amounts', () {
      final r = synqpayApproval({
        'transactionStatus': 'CAPTURED',
        'authorizationNumber': '1',
        'creditTerms': 'INSTALLMENTS',
        'noOtherInstallmentPayments': 2,
        'firstPayment': 3400,
        'otherPayment': 3300,
      });

      expect(r['credit_type'], '8');
      expect(r['installments'], 3);
      expect(r['first_payment'], 34.0);
      expect(r['fixed_payment'], 33.0);
    });
  });

  group('selection', () {
    KioskPaymentConfig config({Map<String, dynamic> settings = const {}}) =>
        KioskPaymentConfig(
          vendor: synqpayVendor,
          config: {'host': '192.168.68.57', 'tls': true, ...settings},
        );

    test('an unpaired terminal leaves card payment off', () {
      final s = PaymentTerminalSelection.select(config());

      expect(s.status, PaymentTerminalSelectionStatus.incomplete);
      expect(s.isAvailable, isFalse);
    });

    test('the key paired on the kiosk turns it on', () {
      final s = PaymentTerminalSelection.select(
        config().withLocalOverrides({'api_key': 'abcd1234'}),
      );

      expect(s.status, PaymentTerminalSelectionStatus.ready);
      expect(s.terminal, isA<SynqpayPaymentTerminal>());
      expect(
        (s.terminal as SynqpayPaymentTerminal).settings.apiKey,
        'abcd1234',
      );
    });

    test('a key from the dashboard works without pairing', () {
      final s = PaymentTerminalSelection.select(
        config(settings: {'api_key': 'feed0001'}),
      );

      expect(s.status, PaymentTerminalSelectionStatus.ready);
    });
  });
}
