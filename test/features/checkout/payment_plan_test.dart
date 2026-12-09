import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/domain/payment_plan.dart';
import 'package:kiosk/src/features/checkout/presentation/payment_plan_dialog.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

void main() {
  const threeFreeTwelveMax = InstallmentPolicy(
    maxFreePayments: 3,
    maxPayments: 12,
    minPayment: 50,
  );

  group('InstallmentPolicy.plansFor', () {
    test('one payment, then interest-free, then credit payments', () {
      final plans = threeFreeTwelveMax.plansFor(1200);

      expect(plans.first, PaymentPlan.single);
      expect(plans.map((p) => p.payments), [for (var n = 1; n <= 12; n++) n]);
      expect(plans[1], PaymentPlan.installments(2));
      expect(plans[2], PaymentPlan.installments(3));
      expect(plans[3], PaymentPlan.credit(4));
      expect(plans.last, PaymentPlan.credit(12));
    });

    test('the minimum per payment caps the number of payments', () {
      // ₪50 a payment at least: ₪100 splits in 2, ₪99.99 not at all.
      expect(threeFreeTwelveMax.plansFor(100), [
        PaymentPlan.single,
        PaymentPlan.installments(2),
      ]);
      expect(threeFreeTwelveMax.plansFor(99.99), [PaymentPlan.single]);
      expect(threeFreeTwelveMax.offersFor(99.99), isFalse);
      // ₪350: 7 payments of ₪50.
      expect(threeFreeTwelveMax.plansFor(350).last, PaymentPlan.credit(7));
    });

    test('the odd agorot go on the first payment, so the rest must reach the '
        'minimum', () {
      // ₪100.01 / 2 = ₪50.00 + ₪50.01: allowed; ₪149.99 / 3 = ₪49.99 each.
      expect(threeFreeTwelveMax.plansFor(100.01), hasLength(2));
      expect(threeFreeTwelveMax.plansFor(149.99), hasLength(2));
    });

    test('credit: at least 3 payments of at least ₪25 (card companies)', () {
      const creditOnly = InstallmentPolicy(maxPayments: 6);
      expect(creditOnly.plansFor(1000), [
        PaymentPlan.single,
        for (var n = 3; n <= 6; n++) PaymentPlan.credit(n),
      ]);
      // ₪100 without a store minimum: interest-free up to 3, credit only up to
      // 4 (₪25 each).
      const noMinimum = InstallmentPolicy(maxFreePayments: 3, maxPayments: 12);
      expect(noMinimum.plansFor(100).last, PaymentPlan.credit(4));
      expect(creditOnly.plansFor(74.99), [PaymentPlan.single]);
    });

    test('interest-free only', () {
      const freeOnly = InstallmentPolicy(maxFreePayments: 3, maxPayments: 3);
      expect(
        freeOnly.plansFor(10).map((p) => p.kind),
        everyElement(isNot(PaymentPlanKind.credit)),
      );
    });

    test('off: never asks', () {
      expect(InstallmentPolicy.off.offersFor(5000), isFalse);
      expect(InstallmentPolicy.off.plansFor(5000), [PaymentPlan.single]);
    });

    test('never offers a payment under one agora', () {
      const policy = InstallmentPolicy(maxFreePayments: 12, maxPayments: 12);
      expect(policy.plansFor(0.03), hasLength(3));
    });
  });

  group('InstallmentPolicy.fromJson', () {
    test('reads the dashboard setting', () {
      expect(
        InstallmentPolicy.fromJson({
          'max_free_payments': 3,
          'max_payments': 12,
          'min_payment': 50,
        }),
        threeFreeTwelveMax,
      );
    });

    test('anything unusable is off or clamped', () {
      expect(InstallmentPolicy.fromJson(null), InstallmentPolicy.off);
      expect(InstallmentPolicy.fromJson('3'), InstallmentPolicy.off);
      expect(
        InstallmentPolicy.fromJson({'max_free_payments': 5, 'max_payments': 2}),
        const InstallmentPolicy(maxFreePayments: 2, maxPayments: 2),
      );
      expect(
        InstallmentPolicy.fromJson({'max_payments': 99, 'min_payment': -1}),
        const InstallmentPolicy(maxPayments: PaymentPlan.maxPayments),
      );
    });
  });

  test('an interest-free split puts the odd agorot on the first payment', () {
    expect(PaymentPlan.installments(3).splitMinor(10000), (
      first: 3334,
      other: 3333,
    ));
    expect(PaymentPlan.single.splitMinor(10000), (first: 10000, other: 0));
  });

  test('a split needs at least two payments', () {
    expect(() => PaymentPlan.installments(1), throwsRangeError);
    expect(() => PaymentPlan.credit(37), throwsRangeError);
  });

  group('KioskPaymentConfig.installments', () {
    test('reads the effective setting and round-trips it', () {
      final config = KioskPaymentConfig.fromJson({
        'enabled': true,
        'vendor': 'synqpay',
        'installments': {
          'max_free_payments': 3,
          'max_payments': 12,
          'min_payment': 50,
        },
      });
      expect(config.installments, threeFreeTwelveMax);
      expect(KioskPaymentConfig.fromJson(config.toJson()), config);
    });

    test('a backend that predates it splits nothing', () {
      expect(
        KioskPaymentConfig.fromJson({'enabled': true}).installments,
        InstallmentPolicy.off,
      );
    });

    test('the terminal settings ignore what the checkout only shows', () {
      final a = KioskPaymentConfig.fromJson({
        'enabled': true,
        'vendor': 'synqpay',
        'config': {'host': '10.0.0.5'},
        'card_brands': ['visa'],
        'installments': {'max_free_payments': 3, 'max_payments': 12},
      });
      final b = KioskPaymentConfig.fromJson({
        'enabled': true,
        'vendor': 'synqpay',
        'config': {'host': '10.0.0.5'},
      });
      expect(a, isNot(b));
      expect(a.terminalSettings, b.terminalSettings);
    });
  });

  group('PaymentPlanDialog', () {
    Future<List<PaymentPlan?>> pump(
      WidgetTester tester, {
      double total = 1200,
    }) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <PaymentPlan?>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async => results.add(
                  await showPaymentPlanDialog(
                    context,
                    total: total,
                    plans: threeFreeTwelveMax.plansFor(total),
                  ),
                ),
                child: const Text('pay'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pay'));
      await tester.pumpAndSettle();
      return results;
    }

    Future<void> more(WidgetTester tester, [int times = 1]) async {
      for (var i = 0; i < times; i++) {
        await tester.tap(find.byKey(PaymentPlanDialog.moreKey));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('steps through the payments, describing each', (tester) async {
      final results = await pump(tester);

      expect(find.text('TOTAL TO PAY'), findsOneWidget);
      expect(find.text('₪1,200.00'), findsOneWidget);
      expect(find.text('One payment'), findsOneWidget);
      expect(find.text('Up to 3 payments without interest'), findsOneWidget);

      await more(tester, 2);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('3 payments of'), findsOneWidget);
      expect(find.text('₪400.00'), findsOneWidget);
      expect(find.text('Up to 3 payments without interest'), findsOneWidget);

      await more(tester, 9);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('12 payments of about'), findsOneWidget);
      expect(find.text('₪100.00'), findsOneWidget);
      expect(find.text("+ the card company's interest"), findsOneWidget);
      expect(find.text('Credit · card company interest'), findsOneWidget);
      // The last choice: + does nothing more.
      await more(tester);
      expect(find.text('12'), findsOneWidget);

      for (var i = 0; i < 9; i++) {
        await tester.tap(find.byKey(PaymentPlanDialog.fewerKey));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Continue to payment'));
      await tester.pumpAndSettle();
      expect(results, [PaymentPlan.installments(3)]);
    });

    testWidgets('an uneven split shows the larger first payment', (
      tester,
    ) async {
      await pump(tester, total: 1000);
      await more(tester, 2);
      expect(find.text('First payment'), findsOneWidget);
      expect(find.text('₪333.34'), findsOneWidget);
      expect(find.text('Then 2 payments of'), findsOneWidget);
      expect(find.text('₪333.33'), findsOneWidget);
    });

    testWidgets('no overflow on the 10" kiosk with large text, any plan', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: PaymentPlanDialog(
                total: 1192,
                plans: threeFreeTwelveMax.plansFor(1192),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // One payment, an uneven split (2 × ₪596 is even; 3 isn't), credit.
      for (var step = 0; step < 4; step++) {
        expect(tester.takeException(), isNull, reason: 'step $step');
        await tester.tap(find.byKey(PaymentPlanDialog.moreKey));
        await tester.pumpAndSettle();
      }
      expect(find.text("+ the card company's interest"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one payment is preselected; back cancels', (tester) async {
      final results = await pump(tester);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(results, [null]);

      await tester.tap(find.text('pay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue to payment'));
      await tester.pumpAndSettle();
      expect(results.last, PaymentPlan.single);
    });
  });
}
