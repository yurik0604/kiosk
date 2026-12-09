import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/format/currency.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/button_label.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/payment_plan.dart';

/// Asks the shopper how many payments to split a card payment of [total] into,
/// from [plans] (one payment first, then the interest-free ones, then the
/// credit ones). Returns the chosen plan, or null when the shopper goes back.
Future<PaymentPlan?> showPaymentPlanDialog(
  BuildContext context, {
  required double total,
  required List<PaymentPlan> plans,
}) {
  HapticFeedback.selectionClick();
  return showDialog<PaymentPlan>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => PaymentPlanDialog(total: total, plans: plans),
  );
}

/// A − / + stepper over [plans], starting at one payment. Under it the total,
/// and under that what each payment comes to: the first payment and the rest
/// (interest-free), or an estimate plus the card company's interest (credit).
@visibleForTesting
class PaymentPlanDialog extends StatefulWidget {
  const PaymentPlanDialog({
    super.key,
    required this.total,
    required this.plans,
  });

  final double total;
  final List<PaymentPlan> plans;

  @visibleForTesting
  static const fewerKey = ValueKey('payment-plan-fewer');
  @visibleForTesting
  static const moreKey = ValueKey('payment-plan-more');

  @override
  State<PaymentPlanDialog> createState() => _PaymentPlanDialogState();
}

class _PaymentPlanDialogState extends State<PaymentPlanDialog> {
  /// Index into [PaymentPlanDialog.plans]; 0 is one payment. The plans needn't
  /// be consecutive numbers (credit may start at 3), so the stepper walks the
  /// list rather than counting.
  int _index = 0;

  /// Which way the number last moved, for its slide.
  int _direction = 1;

  PaymentPlan get _plan => widget.plans[_index];

  /// The most interest-free payments on offer (1: none — splitting is credit
  /// only).
  int get _mostFree => widget.plans
      .where((plan) => plan.kind != PaymentPlanKind.credit)
      .fold(1, (most, plan) => math.max(most, plan.payments));

  bool get _canFewer => _index > 0;
  bool get _canMore => _index < widget.plans.length - 1;

  void _step(int by) {
    final next = (_index + by).clamp(0, widget.plans.length - 1);
    if (next == _index) return;
    HapticFeedback.selectionClick();
    setState(() {
      _direction = by.sign;
      _index = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );
    final plan = _plan;
    final isCredit = plan.kind == PaymentPlanKind.credit;
    final accent = isCredit ? _creditAccent(scheme) : scheme.primary;

    return Dialog(
      insetPadding: const EdgeInsets.all(KioskTokens.spaceL),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
      ),
      backgroundColor: scheme.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceL,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.paymentPlanTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXS),
              // The subtitle: what kind of split this is, in its colour.
              // The store's offer while on one payment or an interest-free
              // split ("up to 3 payments without interest"); the credit terms
              // once the shopper steps past it.
              _KindSubtitle(
                text: isCredit
                    ? l10n.paymentPlanCreditTag
                    : _mostFree >= 2
                    ? l10n.paymentPlanFreeUpTo(_mostFree)
                    : l10n.paymentPlanFreeSection,
                color: accent,
              ),
              const SizedBox(height: KioskTokens.spaceL),
              // The stepper: − count +.
              Row(
                children: [
                  _StepButton(
                    key: PaymentPlanDialog.fewerKey,
                    icon: Icons.remove_rounded,
                    label: l10n.paymentPlanFewer,
                    color: accent,
                    onStep: _canFewer ? () => _step(-1) : null,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _SlidingNumber(
                          value: plan.payments,
                          direction: _direction,
                          style: theme.textTheme.displayLarge?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                          ),
                        ),
                        Text(
                          l10n.paymentPlanCountLabel(plan.payments),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _StepButton(
                    key: PaymentPlanDialog.moreKey,
                    icon: Icons.add_rounded,
                    label: l10n.paymentPlanMore,
                    color: accent,
                    onStep: _canMore ? () => _step(1) : null,
                  ),
                ],
              ),
              const SizedBox(height: KioskTokens.spaceL),
              _AmountPanel(
                plan: plan,
                total: widget.total,
                accent: accent,
                fmt: fmt,
                l10n: l10n,
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: ButtonLabel(l10n.back),
                    ),
                  ),
                  const SizedBox(width: KioskTokens.spaceS),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(plan),
                      style: FilledButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      child: ButtonLabel(l10n.paymentPlanContinue),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The colour of credit payments (they cost the shopper interest): the theme's
/// tertiary, darkened enough to read as text and to carry white text — some
/// accents' tertiary is a pale tone.
Color _creditAccent(ColorScheme scheme) {
  final hsl = HSLColor.fromColor(scheme.tertiary);
  return hsl.lightness > 0.4 ? hsl.withLightness(0.4).toColor() : hsl.toColor();
}

/// The total and what each payment comes to, in a panel tinted with the
/// plan's colour: the total large, under it the payments as labelled amounts
/// (the first one and the rest, or the equal share; for credit, an estimate
/// plus the card company's interest).
class _AmountPanel extends StatelessWidget {
  const _AmountPanel({
    required this.plan,
    required this.total,
    required this.accent,
    required this.fmt,
    required this.l10n,
  });

  final PaymentPlan plan;
  final double total;
  final Color accent;
  final CurrencyFormat fmt;
  final AppLocalizations l10n;

  /// The breakdown's least height: two lines (a label and an amount), so the
  /// common plans keep one height. A taller one (credit adds its interest
  /// note; a large font scale) grows the panel smoothly instead of
  /// overflowing.
  static const double _breakdownMinHeight = 64;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AnimatedContainer(
      duration: KioskTokens.motionMedium,
      curve: Curves.easeInOut,
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceM,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.12),
            accent.withValues(alpha: 0.04),
          ],
        ),
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        border: Border.all(color: accent.withValues(alpha: 0.20), width: 1.5),
      ),
      child: Column(
        children: [
          Text(
            l10n.paymentPlanAmountLabel.toUpperCase(),
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: KioskTokens.spaceXS),
          _OneLine(
            fmt.format(total),
            // The total's colour on the checkout and terminal screens.
            style: theme.textTheme.displayLarge
                ?.apply(fontSizeFactor: 1.15)
                .copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.8,
                  height: 1.0,
                ),
          ),
          const SizedBox(height: KioskTokens.spaceS),
          Divider(color: accent.withValues(alpha: 0.18), height: 1),
          const SizedBox(height: KioskTokens.spaceS),
          AnimatedSize(
            duration: KioskTokens.motionFast,
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _breakdownMinHeight),
              child: AnimatedSwitcher(
                duration: KioskTokens.motionFast,
                child: KeyedSubtree(
                  key: ValueKey(plan),
                  child: _breakdown(theme),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _breakdown(ThemeData theme) {
    switch (plan.kind) {
      case PaymentPlanKind.single:
        return Center(
          child: _OneLine(
            l10n.paymentPlanOnePayment,
            style: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      case PaymentPlanKind.installments:
        // As the terminal divides it: equal payments, the odd agorot on the
        // first.
        final split = plan.splitMinor((total * 100).round());
        if (split.first == split.other) {
          return _Stat(
            label: l10n.paymentPlanEqualLabel(plan.payments),
            amount: fmt.format(split.other / 100),
            color: accent,
          );
        }
        // Intrinsic height: the divider spans the two amounts.
        return IntrinsicHeight(
          child: Row(
            children: [
              Expanded(
                child: _Stat(
                  label: l10n.paymentPlanFirstLabel,
                  amount: fmt.format(split.first / 100),
                  color: accent,
                ),
              ),
              VerticalDivider(
                color: accent.withValues(alpha: 0.18),
                width: KioskTokens.spaceM,
                indent: 6,
                endIndent: 6,
              ),
              Expanded(
                child: _Stat(
                  label: l10n.paymentPlanRestLabel(plan.payments - 1),
                  amount: fmt.format(split.other / 100),
                  color: accent,
                ),
              ),
            ],
          ),
        );
      case PaymentPlanKind.credit:
        // The card company divides it, with its interest: an estimate.
        return _Stat(
          label: l10n.paymentPlanCreditLabel(plan.payments),
          amount: fmt.format(total / plan.payments),
          note: l10n.paymentPlanInterestNote,
          color: accent,
        );
    }
  }
}

/// A labelled amount: small label, the amount large in [color], and an
/// optional note under it.
class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.amount,
    required this.color,
    this.note,
  });

  final String label;
  final String amount;
  final Color color;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _OneLine(
          label,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        _OneLine(
          amount,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        if (note != null)
          _OneLine(
            note!,
            style: theme.textTheme.labelLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}

/// A round − / + button. Holding it keeps stepping.
class _StepButton extends StatefulWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onStep,
  });

  final IconData icon;
  final String label;
  final Color color;

  /// Null at the end of the range: the button is disabled.
  final VoidCallback? onStep;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  static const double _size = 80;
  static const Duration _repeat = Duration(milliseconds: 140);

  Timer? _timer;

  void _startRepeat() {
    _timer?.cancel();
    _timer = Timer.periodic(_repeat, (_) {
      final step = widget.onStep;
      if (step == null) return _stopRepeat();
      step();
    });
  }

  void _stopRepeat() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void didUpdateWidget(covariant _StepButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onStep == null) _stopRepeat();
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onStep != null;
    final color = enabled
        ? widget.color
        : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onLongPressStart: enabled ? (_) => _startRepeat() : null,
        onLongPressEnd: (_) => _stopRepeat(),
        onLongPressCancel: _stopRepeat,
        child: AnimatedContainer(
          duration: KioskTokens.motionFast,
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: enabled ? 0.10 : 0.05),
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onStep,
              child: Icon(widget.icon, size: 40, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// The number of payments; slides up when it grows, down when it shrinks.
class _SlidingNumber extends StatelessWidget {
  const _SlidingNumber({
    required this.value,
    required this.direction,
    this.style,
  });

  final int value;
  final int direction;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: KioskTokens.motionFast,
        transitionBuilder: (child, animation) {
          final incoming = child.key == ValueKey(value);
          final from = Offset(0, incoming ? 0.4 * direction : -0.4 * direction);
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: from, end: Offset.zero).animate(animation),
              child: child,
            ),
          );
        },
        child: Text('$value', key: ValueKey(value), style: style),
      ),
    );
  }
}

/// The dialog's subtitle: the kind of split (no interest, or credit), in the
/// plan's colour; cross-fades as the kind changes.
class _KindSubtitle extends StatelessWidget {
  const _KindSubtitle({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: KioskTokens.motionFast,
      child: _OneLine(
        text,
        key: ValueKey(text),
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Centred text kept on one line: shrinks rather than wraps.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, textAlign: TextAlign.center, style: style),
  );
}
