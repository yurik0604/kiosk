import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/widgets/button_label.dart';

void main() {
  Future<Size> buttonIn(WidgetTester tester, double width, String text) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 80),
              padding: const EdgeInsets.symmetric(horizontal: 32),
              textStyle: const TextStyle(fontSize: 28),
            ),
          ),
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: OutlinedButton(onPressed: () {}, child: ButtonLabel(text)),
            ),
          ),
        ),
      ),
    );
    return tester.getSize(find.byType(OutlinedButton));
  }

  testWidgets('a label too long for its button shrinks instead of wrapping', (
    tester,
  ) async {
    // The member modal on a 10" tablet: "CANCEL" in a narrow button.
    final size = await buttonIn(tester, 126, 'CANCEL');
    expect(size.height, 80, reason: 'one line: the button keeps its height');
    final text = tester.widget<Text>(find.text('CANCEL'));
    expect(text.maxLines, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a label that fits keeps the full text size', (tester) async {
    await buttonIn(tester, 400, 'CANCEL');
    final fitted = tester.getSize(find.byType(FittedBox));
    final text = tester.getSize(find.text('CANCEL'));
    expect(fitted, text, reason: 'not scaled down');
  });
}
