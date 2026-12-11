import 'package:flutter/widgets.dart';

/// A [Text] whose lines are balanced, like CSS `text-wrap: balance`: it keeps
/// the line count plain wrapping would give, but narrows the text to the
/// smallest width that still fits in that many lines, so the lines come out
/// about the same length — no single word left alone on the last line.
///
/// Meant for short display text (titles, a one- or two-line subtitle): each
/// build measures the text a few times to find the width.
class BalancedText extends StatelessWidget {
  const BalancedText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Halvings of the search range; the width then lands within
  /// 1/2^10 of the available width of the narrowest fit.
  static const int _searchSteps = 10;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      data,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || data.isEmpty) return text;

        final painter = TextPainter(
          // Measured with the same style the Text will paint with.
          text: TextSpan(
            text: data,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: maxLines,
        );
        try {
          int linesAt(double width) {
            painter.layout(maxWidth: width);
            return painter.didExceedMaxLines
                ? -1
                : painter.computeLineMetrics().length;
          }

          final lines = linesAt(maxWidth);
          // One line has nothing to balance; text cut short keeps the full
          // width so it shows as much as it can.
          if (lines <= 1) return text;

          // The narrowest width still giving [lines] lines: never below the
          // longest word, never above the available width.
          var fits = maxWidth;
          var tooNarrow = painter.minIntrinsicWidth;
          for (var i = 0; i < _searchSteps; i++) {
            final width = (fits + tooNarrow) / 2;
            final at = linesAt(width);
            if (at != -1 && at <= lines) {
              fits = width;
            } else {
              tooNarrow = width;
            }
          }
          // Aligned to the start, so the narrower text holds even when the
          // parent hands down a fixed width.
          return Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: 1,
            heightFactor: 1,
            child: ConstrainedBox(
              // Rounded up so the Text's own layout, at this exact width,
              // never wraps one word earlier than the measurement did.
              constraints: BoxConstraints(maxWidth: fits.ceilToDouble() + 1),
              child: text,
            ),
          );
        } finally {
          painter.dispose();
        }
      },
    );
  }
}
