import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/widgets/numeric_keypad.dart';

void main() {
  late List<String> typed;

  Future<void> pumpKeypad(WidgetTester tester) async {
    typed = [];
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumericKeypad(
            onDigit: typed.add,
            onBackspace: () => typed.add('⌫'),
            onClear: () => typed.add('clear'),
            canClear: true,
          ),
        ),
      ),
    );
  }

  testWidgets('a digit is entered on touch, not on release', (tester) async {
    await pumpKeypad(tester);
    final gesture = await tester.startGesture(tester.getCenter(find.text('5')));
    expect(typed, ['5']);
    await gesture.up();
    expect(typed, ['5']);
  });

  testWidgets('fast typing with overlapping touches keeps every digit', (
    tester,
  ) async {
    await pumpKeypad(tester);
    final five = tester.getCenter(find.text('5'));
    final zero = tester.getCenter(find.text('0'));
    // The next finger lands before the previous one lifts — on the same key
    // too ("0 5 5").
    final first = await tester.startGesture(zero, pointer: 1);
    final second = await tester.startGesture(five, pointer: 2);
    final third = await tester.startGesture(five, pointer: 3);
    await first.up();
    await second.up();
    await third.up();
    expect(typed, ['0', '5', '5']);
  });

  testWidgets('clear and backspace are off with nothing typed', (tester) async {
    typed = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumericKeypad(
            onDigit: typed.add,
            onBackspace: () => typed.add('⌫'),
            onClear: () => typed.add('clear'),
            canClear: false,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.backspace_rounded));
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    expect(typed, isEmpty);
  });
}
