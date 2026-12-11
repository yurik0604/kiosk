import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/widgets/balanced_text.dart';

void main() {
  // The test font draws every glyph as a square of the font size, so widths
  // are exact: at 10px, "aaaa bbbb" is 90px wide.
  const style = TextStyle(fontSize: 10);

  Future<RenderParagraph> pump(
    WidgetTester tester,
    String text, {
    double width = 100,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: BalancedText(text, style: style),
          ),
        ),
      ),
    );
    return tester.renderObject<RenderParagraph>(find.byType(RichText));
  }

  int lineCount(RenderParagraph p) => p
      .getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: p.text.toPlainText().length),
      )
      .map((b) => b.top)
      .toSet()
      .length;

  testWidgets('a lone last word is pulled up into balanced lines', (
    tester,
  ) async {
    // Plain wrapping at 100px: "aaaa bbbb" / "cccc dddd" / "ee" — "ee" alone.
    // Balanced: the same 3 lines, no wider than the text needs.
    final p = await pump(tester, 'aaaa bbbb cccc dddd ee');
    expect(lineCount(p), 3);
    expect(p.size.width, lessThan(100));
  });

  testWidgets('two lines come out about the same length', (tester) async {
    // Plain wrapping at 150px: "aaaa bbbb cccc" (140) / "dd" (20).
    final p = await pump(tester, 'aaaa bbbb cccc dd', width: 150);
    expect(lineCount(p), 2);
    // Balanced: "aaaa bbbb" (90) / "cccc dd" (70).
    expect(p.size.width, lessThan(100));
  });

  testWidgets('text that fits one line is left as it is', (tester) async {
    final p = await pump(tester, 'aaaa bbbb');
    expect(lineCount(p), 1);
  });
}
