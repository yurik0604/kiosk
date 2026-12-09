import 'package:flutter/material.dart';

/// A button's label, kept on one line: when it doesn't fit the button (a long
/// translation, a narrow modal) the text shrinks to fit instead of wrapping.
/// Otherwise it is the button's own text style, at full size.
class ButtonLabel extends StatelessWidget {
  const ButtonLabel(this.text, {super.key, this.style});

  final String text;

  /// Laid over the button's text style (colour, weight…).
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, softWrap: false, style: style),
    );
  }
}
