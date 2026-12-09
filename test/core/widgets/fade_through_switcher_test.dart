import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/widgets/fade_through_switcher.dart';

Widget _view(String name, double height) => SizedBox(
  key: ValueKey(name),
  width: 200,
  height: height,
  child: Text(name),
);

Future<void> _show(WidgetTester tester, Widget view) => tester.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: FadeThroughSwitcher(key: const ValueKey('switcher'), child: view),
    ),
  ),
);

double _opacity(WidgetTester tester, String name) {
  final opacity = tester.widget<Opacity>(
    find.ancestor(of: find.text(name), matching: find.byType(Opacity)).first,
  );
  return opacity.opacity;
}

void main() {
  testWidgets('the old view is gone before the new one shows', (tester) async {
    await _show(tester, _view('pay', 540));
    await _show(tester, _view('cancelled', 300));

    // Early on only the old view is visible, fading out.
    await tester.pump(const Duration(milliseconds: 60));
    expect(_opacity(tester, 'pay'), inExclusiveRange(0, 1));
    expect(_opacity(tester, 'cancelled'), 0);

    // Once it has faded out it leaves; the new one fades in.
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('pay'), findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    expect(_opacity(tester, 'cancelled'), inExclusiveRange(0, 1));

    await tester.pumpAndSettle();
    expect(find.text('pay'), findsNothing);
    expect(_opacity(tester, 'cancelled'), 1);
  });

  testWidgets('the modal glides to the new view\'s height', (tester) async {
    final switcher = find.byKey(const ValueKey('switcher'));
    await _show(tester, _view('pay', 540));
    expect(tester.getSize(switcher).height, 540);

    await _show(tester, _view('cancelled', 300));
    // Frame by frame, as on a device.
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final midway = tester.getSize(switcher).height;
    expect(midway, inExclusiveRange(300, 540));

    await tester.pumpAndSettle();
    expect(tester.getSize(switcher).height, 300);
  });
}
