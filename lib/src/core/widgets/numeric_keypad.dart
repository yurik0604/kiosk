import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../theme/modal_scale.dart';

/// A large, LTR, digit-only keypad for kiosk numeric entry (member number,
/// phone number, etc.). Stateless and callback-driven — the parent owns the
/// accumulated input string. Reused by the member lookup and phone-entry
/// dialogs so both share one keypad implementation.
class NumericKeypad extends StatelessWidget {
  const NumericKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    required this.canClear,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final bool canClear;

  @override
  Widget build(BuildContext context) {
    final gap = ModalScale.of(context)(KioskTokens.spaceS);
    return Directionality(
      // Digits stay left-to-right even in RTL locales.
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          _row(['1', '2', '3'], gap),
          SizedBox(height: gap),
          _row(['4', '5', '6'], gap),
          SizedBox(height: gap),
          _row(['7', '8', '9'], gap),
          SizedBox(height: gap),
          Row(
            children: [
              Expanded(
                child: _KeyButton.action(
                  icon: Icons.refresh_rounded,
                  onPressed: canClear ? onClear : null,
                ),
              ),
              SizedBox(width: gap),
              Expanded(
                child: _KeyButton.digit('0', onPressed: () => onDigit('0')),
              ),
              SizedBox(width: gap),
              Expanded(
                child: _KeyButton.action(
                  icon: Icons.backspace_rounded,
                  onPressed: canClear ? onBackspace : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(List<String> digits, double gap) {
    return Row(
      children: [
        for (var i = 0; i < digits.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: _KeyButton.digit(
              digits[i],
              onPressed: () => onDigit(digits[i]),
            ),
          ),
        ],
      ],
    );
  }
}

/// The value display that sits above a [NumericKeypad]: a forced-LTR box with
/// tabular figures, showing [input] or a dimmed [placeholder] when empty.
class KeypadDisplay extends StatelessWidget {
  const KeypadDisplay({
    super.key,
    required this.input,
    required this.placeholder,
  });

  final String input;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isEmpty = input.isEmpty;
    final ms = ModalScale.of(context);
    return Container(
      height: ms.touch(88),
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: ms(KioskTokens.spaceL)),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(ms(KioskTokens.radiusMedium)),
        border: Border.all(
          color: isEmpty ? scheme.outlineVariant : scheme.primary,
          width: isEmpty ? 1 : 2,
        ),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            isEmpty ? placeholder : input,
            maxLines: 1,
            style: theme.textTheme.displayMedium?.copyWith(
              color: isEmpty
                  ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
                  : scheme.onSurface,
              fontWeight: isEmpty ? FontWeight.w500 : FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              letterSpacing: isEmpty ? 0 : 4,
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyButton extends StatelessWidget {
  const _KeyButton._({this.label, this.icon, required this.onPressed});

  factory _KeyButton.digit(String label, {required VoidCallback onPressed}) =>
      _KeyButton._(label: label, onPressed: onPressed);

  factory _KeyButton.action({
    required IconData icon,
    required VoidCallback? onPressed,
  }) => _KeyButton._(icon: icon, onPressed: onPressed);

  final String? label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    final isDigit = label != null;
    final ms = ModalScale.of(context);
    return SizedBox(
      height: ms.touch(84),
      child: Material(
        color: isDigit ? scheme.surfaceContainerHigh : scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ms(KioskTokens.radiusMedium)),
        ),
        clipBehavior: Clip.antiAlias,
        // A key acts the moment it is touched, and every touch counts: a tap
        // (which fires on release, and ignores a second finger on the same key
        // until the first lifts) made fast typing lag and drop repeated
        // digits. The ink is feedback only; screen readers still activate the
        // key through its semantics.
        child: Semantics(
          button: true,
          enabled: enabled,
          onTap: onPressed,
          child: Listener(
            onPointerDown: enabled ? (_) => onPressed!() : null,
            child: InkWell(
              onTap: enabled ? () {} : null,
              excludeFromSemantics: true,
              child: Center(
                child: isDigit
                    ? Text(
                        label!,
                        style: ms
                            .text(theme.textTheme.displaySmall)
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      )
                    : Icon(
                        icon,
                        size: ms.font(32),
                        color: enabled
                            ? scheme.onSurfaceVariant
                            : scheme.onSurfaceVariant.withValues(alpha: 0.35),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A stateful controller mixin-free helper: accumulates a digit string with a
/// max length, firing haptics. Kept small and local so both keypad hosts can
/// reuse the same accumulation semantics.
class KeypadInput extends ChangeNotifier {
  KeypadInput({this.maxLength = 16});

  final int maxLength;
  String _value = '';

  String get value => _value;
  bool get isNotEmpty => _value.isNotEmpty;

  void append(String digit) {
    if (_value.length >= maxLength) return;
    HapticFeedback.selectionClick();
    _value = '$_value$digit';
    notifyListeners();
  }

  void backspace() {
    if (_value.isEmpty) return;
    HapticFeedback.selectionClick();
    _value = _value.substring(0, _value.length - 1);
    notifyListeners();
  }

  void clear() {
    if (_value.isEmpty) return;
    HapticFeedback.selectionClick();
    _value = '';
    notifyListeners();
  }
}
