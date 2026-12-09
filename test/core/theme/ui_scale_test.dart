import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/theme/ui_scale.dart';

void main() {
  Future<Size> pumpOnScreen(WidgetTester tester, Size screen) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late Size seen;
    await tester.pumpWidget(
      UiScale(
        child: Builder(
          builder: (context) {
            seen = MediaQuery.sizeOf(context);
            return const SizedBox.expand();
          },
        ),
      ),
    );
    return seen;
  }

  test('factor is 1 up to the design size, proportional above, capped', () {
    expect(UiScale.factorFor(const Size(600, 960)), 1.0);
    expect(UiScale.factorFor(const Size(800, 1280)), 1.0);
    expect(UiScale.factorFor(const Size(1080, 1920)), 1.35);
    expect(UiScale.factorFor(const Size(4000, 6000)), UiScale.maxFactor);
  });

  testWidgets('the design tablet is laid out unscaled', (tester) async {
    final seen = await pumpOnScreen(tester, const Size(800, 1280));
    expect(seen, const Size(800, 1280));
  });

  testWidgets('a 13" FHD screen lays out at the design size', (tester) async {
    final seen = await pumpOnScreen(tester, const Size(1080, 1920));
    expect(seen.shortestSide, closeTo(UiScale.designShortestSide, 0.01));
    expect(seen.longestSide, closeTo(1920 / 1.35, 0.01));
  });

  testWidgets('taps land on the scaled-up widget', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var taps = 0;
    await tester.pumpWidget(
      UiScale(
        child: Align(
          alignment: Alignment.topLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );

    // Laid out as 100×100 at the top-left, painted 135×135 on screen.
    expect(tester.getSize(find.byType(GestureDetector)), const Size(100, 100));
    await tester.tapAt(const Offset(130, 130));
    expect(taps, 1);
    await tester.tapAt(const Offset(140, 140));
    expect(taps, 1);
  });
}
