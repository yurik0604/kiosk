import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/presentation/thank_you_stage.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

Future<void> _show(
  WidgetTester tester, {
  bool showTakeItems = true,
  VoidCallback? onFinish,
  Duration autoClose = const Duration(seconds: 10),
}) async {
  tester.view.physicalSize = const Size(1080, 1920);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: ThankYouStage(
            showTakeItems: showTakeItems,
            autoClose: autoClose,
            onFinish: onFinish ?? () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  const takeItems = 'All done — you can now take your items from the basket.';

  testWidgets('tells the shopper to take the items from the basket', (
    tester,
  ) async {
    await _show(tester);
    expect(find.text('Thank you!'), findsOneWidget);
    expect(find.text(takeItems), findsOneWidget);
  });

  testWidgets('after a detach the items are already out: no basket message', (
    tester,
  ) async {
    await _show(tester, showTakeItems: false);
    expect(find.text('Thank you!'), findsOneWidget);
    expect(find.text(takeItems), findsNothing);
  });

  testWidgets('finishes on the button, or on its own after the countdown', (
    tester,
  ) async {
    var finished = 0;
    await _show(
      tester,
      autoClose: const Duration(seconds: 3),
      onFinish: () => finished++,
    );
    await tester.tap(find.byType(FilledButton));
    expect(finished, 1);

    await tester.pump(const Duration(seconds: 3));
    expect(finished, 2);
  });
}
