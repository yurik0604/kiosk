import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/presentation/thank_you_dialog.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

Future<void> _open(WidgetTester tester, {required bool showTakeItems}) async {
  tester.view.physicalSize = const Size(1080, 1920);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showThankYouDialog(
              context: context,
              showTakeItems: showTakeItems,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  const takeItems = 'All done — you can now take your items from the basket.';

  testWidgets('tells the shopper to take the items from the basket', (
    tester,
  ) async {
    await _open(tester, showTakeItems: true);
    expect(find.text('Thank you!'), findsOneWidget);
    expect(find.text(takeItems), findsOneWidget);
  });

  testWidgets('after a detach the items are already out: no basket message', (
    tester,
  ) async {
    await _open(tester, showTakeItems: false);
    expect(find.text('Thank you!'), findsOneWidget);
    expect(find.text(takeItems), findsNothing);
  });
}
