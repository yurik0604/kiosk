import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/modal_scale.dart';
import '../../../core/widgets/idle_timeout_detector.dart';
import '../../../core/widgets/numeric_keypad.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/current_shopper_controller.dart';
import '../data/member_controller.dart';
import '../domain/member.dart';
import '../domain/member_state.dart';

/// Result returned by [showMemberLookupDialog].
///
/// - `true`  → start session (member attached or user pressed Skip)
/// - `false` → user dismissed the dialog without committing to a session
enum MemberLookupOutcome { attached, skipped, cancelled }

/// Displays the membership lookup modal. Returns once the user has either:
///   * successfully attached a member ([MemberLookupOutcome.attached])
///   * chosen to skip and continue as a guest ([MemberLookupOutcome.skipped])
///   * dismissed the dialog without proceeding ([MemberLookupOutcome.cancelled])
Future<MemberLookupOutcome> showMemberLookupDialog(BuildContext context) async {
  final result = await showDialog<MemberLookupOutcome>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    builder: (_) => const _MemberLookupDialog(),
  );
  return result ?? MemberLookupOutcome.cancelled;
}

class _MemberLookupDialog extends ConsumerStatefulWidget {
  const _MemberLookupDialog();

  @override
  ConsumerState<_MemberLookupDialog> createState() =>
      _MemberLookupDialogState();
}

class _MemberLookupDialogState extends ConsumerState<_MemberLookupDialog> {
  static const int _maxLength = 16;

  String _input = '';

  void _appendDigit(String d) {
    if (_input.length >= _maxLength) return;
    HapticFeedback.selectionClick();
    setState(() => _input = '$_input$d');
  }

  void _backspace() {
    if (_input.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _input = _input.substring(0, _input.length - 1));
  }

  void _clearInput() {
    if (_input.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _input = '');
  }

  Future<void> _submit() async {
    if (_input.isEmpty) return;
    HapticFeedback.mediumImpact();
    final ok = await ref.read(memberControllerProvider.notifier).lookup(_input);
    if (!mounted) return;
    if (ok) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  void _skip() {
    HapticFeedback.lightImpact();
    ref.read(memberControllerProvider.notifier).clear();
    Navigator.of(context).pop(MemberLookupOutcome.skipped);
  }

  /// Not a member, but the shopper wants to keep going with the number they
  /// typed — save it as an anonymous (guest) phone so downstream flows (e.g. an
  /// SMS receipt) can use it, then continue the session as a guest.
  void _continueWithGuestPhone(String phone) {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) {
      _skip();
      return;
    }
    HapticFeedback.mediumImpact();
    ref.read(memberControllerProvider.notifier).clear();
    ref.read(currentShopperProvider.notifier).setPhone(trimmed);
    Navigator.of(context).pop(MemberLookupOutcome.skipped);
  }

  void _cancel() {
    HapticFeedback.lightImpact();
    ref.read(memberControllerProvider.notifier).clear();
    Navigator.of(context).pop(MemberLookupOutcome.cancelled);
  }

  void _retry() {
    HapticFeedback.selectionClick();
    ref.read(memberControllerProvider.notifier).clear();
    // Keep the input so the user can edit it instead of retyping.
  }

  void _continueAttached() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(MemberLookupOutcome.attached);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final memberState = ref.watch(memberControllerProvider);

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: ms(KioskTokens.spaceXL),
        vertical: ms(KioskTokens.spaceL),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ms(KioskTokens.radiusLarge)),
      ),
      backgroundColor: scheme.surface,
      child: IdleTimeoutDetector(
        // Pause the timer while a lookup is in flight so a slow server can't
        // dismiss the modal mid-request.
        enabled: memberState.status != MemberStatus.looking,
        timeout: const Duration(minutes: 1),
        onTimeout: _cancel,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: ms(720)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              ms(KioskTokens.spaceXL),
              ms(KioskTokens.spaceXL),
              ms(KioskTokens.spaceXL),
              ms(KioskTokens.spaceL),
            ),
            child: AnimatedSwitcher(
              duration: KioskTokens.motionMedium,
              // Outgoing views disappear instantly so the user doesn't see the
              // old view ghosting on top of the new one during the cross-fade.
              // Only the incoming view animates.
              reverseDuration: Duration.zero,
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              // Size to the *current* child only so the dialog adopts the new
              // view's height immediately rather than measuring the union of
              // outgoing + incoming children (which makes the dialog briefly
              // taller during a fade from the keypad view to the smaller
              // searching/attached/not-found views).
              layoutBuilder: (currentChild, previousChildren) {
                // Stack sizes to the current (new) child, so the dialog snaps
                // to the new view's natural height immediately. Outgoing
                // children keep their own (potentially larger) intrinsic size
                // while fading out — we position them at top-left without
                // forcing them to fit, and clip so they don't bleed past the
                // dialog edges.
                return ClipRect(
                  child: Stack(
                    alignment: Alignment.topCenter,
                    clipBehavior: Clip.hardEdge,
                    children: [
                      ...previousChildren.map(
                        (c) => Positioned(top: 0, left: 0, right: 0, child: c),
                      ),
                      ?currentChild,
                    ],
                  ),
                );
              },
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.04),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: KeyedSubtree(
                key: ValueKey(memberState.status),
                child: _buildBody(theme, memberState),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme, MemberStateData state) {
    switch (state.status) {
      case MemberStatus.looking:
        return _LookingView(query: state.lastQuery ?? _input);
      case MemberStatus.attached:
        return _AttachedView(
          member: state.member!,
          onContinue: _continueAttached,
        );
      case MemberStatus.notFound:
      case MemberStatus.error:
        return _NotFoundView(
          query: state.lastQuery ?? _input,
          message: state.errorMessage,
          onRetry: _retry,
          onContinueWithPhone: () =>
              _continueWithGuestPhone(state.lastQuery ?? _input),
          onSkip: _skip,
        );
      case MemberStatus.idle:
        return _InputView(
          input: _input,
          onDigit: _appendDigit,
          onBackspace: _backspace,
          onClear: _clearInput,
          onSubmit: _submit,
          onSkip: _skip,
          onCancel: _cancel,
        );
    }
  }
}

class _InputView extends StatelessWidget {
  const _InputView({
    required this.input,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    required this.onSubmit,
    required this.onSkip,
    required this.onCancel,
  });

  final String input;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final VoidCallback onSubmit;
  final VoidCallback onSkip;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final hasInput = input.isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: ms(96),
            height: ms(96),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.card_membership_rounded,
              size: ms(48),
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        SizedBox(height: ms(KioskTokens.spaceL)),
        Text(
          l10n.memberLookupTitle,
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.displaySmall)
              ?.copyWith(fontWeight: FontWeight.w800, color: scheme.onSurface),
        ),
        SizedBox(height: ms(KioskTokens.spaceS)),
        Text(
          l10n.memberLookupSubtitle,
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.headlineSmall)
              ?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
        ),
        SizedBox(height: ms(KioskTokens.spaceL)),
        KeypadDisplay(input: input, placeholder: l10n.memberInputPlaceholder),
        SizedBox(height: ms(KioskTokens.spaceL)),
        NumericKeypad(
          onDigit: onDigit,
          onBackspace: onBackspace,
          onClear: onClear,
          canClear: hasInput,
        ),
        SizedBox(height: ms(KioskTokens.spaceL)),
        SizedBox(
          height: ms.touch(KioskTokens.touchTargetLarge),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onCancel,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.symmetric(
                      horizontal: ms(KioskTokens.spaceL),
                    ),
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  child: Text(
                    l10n.cancel.toUpperCase(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: ms.font(24),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              SizedBox(width: ms(KioskTokens.spaceS)),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: hasInput ? onSubmit : onSkip,
                  style: FilledButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(
                      horizontal: ms(KioskTokens.spaceL),
                    ),
                  ),
                  child: Text(
                    (hasInput ? l10n.memberNext : l10n.memberSkip)
                        .toUpperCase(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontSize: ms.font(24),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LookingView extends StatelessWidget {
  const _LookingView({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: _SearchingIndicator()),
        SizedBox(height: ms(KioskTokens.spaceL)),
        Text(
          l10n.memberLooking,
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.displaySmall)
              ?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurface),
        ),
        SizedBox(height: ms(KioskTokens.spaceS)),
        Text(
          query,
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.headlineSmall)
              ?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
                letterSpacing: 2,
              ),
        ),
        SizedBox(height: ms(KioskTokens.spaceXL)),
      ],
    );
  }
}

class _SearchingIndicator extends StatefulWidget {
  const _SearchingIndicator();

  @override
  State<_SearchingIndicator> createState() => _SearchingIndicatorState();
}

class _SearchingIndicatorState extends State<_SearchingIndicator>
    with TickerProviderStateMixin {
  /// Design sizes on a full-size kiosk; scaled per screen via [ModalScale].
  static const double _designSize = 128;
  static const double _designCoreSize = 64;

  late final AnimationController _arc = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  late final AnimationController _icon = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _arc.dispose();
    _pulse.dispose();
    _icon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ms = ModalScale.of(context);
    final size = ms(_designSize);
    final coreSize = ms(_designCoreSize);
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_arc, _pulse, _icon]),
        builder: (context, _) {
          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // Expanding pulse rings — three offset waves give a continuous feel.
              for (int i = 0; i < 3; i++)
                _PulseRing(
                  progress: (_pulse.value + i / 3) % 1,
                  maxSize: size,
                  minSize: coreSize,
                  color: scheme.primary,
                ),
              // Rotating accent arc tracing the outer ring.
              CustomPaint(
                size: Size(size - ms(8), size - ms(8)),
                painter: _ArcPainter(
                  rotation: _arc.value * 2 * math.pi,
                  color: scheme.primary,
                  strokeWidth: 5,
                  sweep: math.pi * 0.55,
                ),
              ),
              // Solid core circle.
              Container(
                width: coreSize,
                height: coreSize,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.25),
                      blurRadius: 18,
                      spreadRadius: 0,
                    ),
                  ],
                ),
                child: Transform.scale(
                  // Subtle breathing on the icon (0.92 → 1.08).
                  scale: 0.92 + (_icon.value * 0.16),
                  child: Icon(
                    Icons.search_rounded,
                    size: ms(36),
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PulseRing extends StatelessWidget {
  const _PulseRing({
    required this.progress,
    required this.maxSize,
    required this.minSize,
    required this.color,
  });

  final double progress;
  final double maxSize;
  final double minSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final size = minSize + (maxSize - minSize) * progress;
    // Fade out as the ring expands; clamp keeps the very-fresh ring just below
    // full opacity so it doesn't overwhelm the core.
    final opacity = (1 - progress).clamp(0.0, 0.55);
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: opacity), width: 2),
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.rotation,
    required this.color,
    required this.strokeWidth,
    required this.sweep,
  });

  final double rotation;
  final Color color;
  final double strokeWidth;
  final double sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      0,
      0,
      size.width,
      size.height,
    ).deflate(strokeWidth / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: sweep,
        colors: [color.withValues(alpha: 0), color],
        transform: GradientRotation(rotation - math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, rotation - math.pi / 2, sweep, false, paint);
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.rotation != rotation ||
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.sweep != sweep;
}

String _localizedTierName(AppLocalizations l10n, String code) {
  switch (code.toLowerCase()) {
    case 'gold':
      return l10n.memberTierGold;
    case 'silver':
      return l10n.memberTierSilver;
    case 'platinum':
      return l10n.memberTierPlatinum;
    default:
      return l10n.memberTierStandard;
  }
}

({String label, String? description}) _localizedBenefit(
  AppLocalizations l10n,
  MemberBenefit benefit,
  Member member,
) {
  switch (benefit.code) {
    case 'member_discount':
      return (
        label: l10n.memberBenefitDiscountLabel(
          _formatPercent(member.discountPct),
        ),
        description: l10n.memberBenefitDiscountDescription,
      );
    case 'free_alterations':
      return (
        label: l10n.memberBenefitFreeAlterationsLabel,
        description: l10n.memberBenefitFreeAlterationsDescription,
      );
    case 'birthday_gift':
      return (
        label: l10n.memberBenefitBirthdayGiftLabel,
        description: l10n.memberBenefitBirthdayGiftDescription,
      );
    case 'early_access':
      return (
        label: l10n.memberBenefitEarlyAccessLabel,
        description: l10n.memberBenefitEarlyAccessDescription,
      );
    default:
      return (label: benefit.label, description: benefit.description);
  }
}

String _formatPercent(double pct) {
  if (pct == pct.roundToDouble()) return pct.toStringAsFixed(0);
  return pct.toStringAsFixed(1);
}

class _AttachedView extends StatelessWidget {
  const _AttachedView({required this.member, required this.onContinue});

  final Member member;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final tier = member.tier;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: ms(96),
            height: ms(96),
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFC8E6C9),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.check_circle_rounded,
              size: ms(56),
              color: const Color(0xFF1B5E20),
            ),
          ),
        ),
        SizedBox(height: ms(KioskTokens.spaceL)),
        Text(
          l10n.memberAttachedTitle(
            member.firstName.isNotEmpty ? member.firstName : member.fullName,
          ),
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.displayLarge)
              ?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
                height: 1.1,
              ),
        ),
        SizedBox(height: ms(KioskTokens.spaceS)),
        Text(
          l10n.memberAttachedBody,
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.headlineSmall)
              ?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
        ),
        if (tier != null && tier.isNotEmpty) ...[
          SizedBox(height: ms(KioskTokens.spaceM)),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KioskTokens.spaceM,
                vertical: KioskTokens.spaceXS,
              ),
              decoration: BoxDecoration(
                color: scheme.tertiary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                l10n.memberTierLabel(_localizedTierName(l10n, tier)),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),
        ],
        if (member.benefits.isNotEmpty) ...[
          SizedBox(height: ms(KioskTokens.spaceL)),
          Container(
            padding: const EdgeInsets.all(KioskTokens.spaceM),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(ms(KioskTokens.radiusMedium)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final benefit in member.benefits)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: KioskTokens.spaceXS / 2,
                    ),
                    child: Builder(
                      builder: (context) {
                        final localized = _localizedBenefit(
                          l10n,
                          benefit,
                          member,
                        );
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.star_rounded,
                              color: scheme.tertiary,
                              size: 24,
                            ),
                            SizedBox(width: ms(KioskTokens.spaceS)),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    localized.label,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: scheme.onSurface,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  if (localized.description != null &&
                                      localized.description!.isNotEmpty)
                                    Text(
                                      localized.description!,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
        SizedBox(height: ms(KioskTokens.spaceXL)),
        SizedBox(
          height: ms.touch(KioskTokens.touchTargetLarge),
          child: FilledButton(
            onPressed: onContinue,
            style: FilledButton.styleFrom(
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: ms(KioskTokens.spaceL)),
            ),
            child: Text(
              l10n.memberContinue.toUpperCase(),
              style: theme.textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontSize: ms.font(24),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NotFoundView extends StatelessWidget {
  const _NotFoundView({
    required this.query,
    required this.message,
    required this.onRetry,
    required this.onContinueWithPhone,
    required this.onSkip,
  });

  final String query;
  final String? message;
  final VoidCallback onRetry;

  /// Continue as a guest, saving the entered number for e.g. an SMS receipt.
  final VoidCallback onContinueWithPhone;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: ms(96),
            height: ms(96),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person_off_rounded,
              size: ms(48),
              color: scheme.onErrorContainer,
            ),
          ),
        ),
        SizedBox(height: ms(KioskTokens.spaceL)),
        Text(
          l10n.memberNotFoundTitle,
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.displaySmall)
              ?.copyWith(fontWeight: FontWeight.w800, color: scheme.onSurface),
        ),
        SizedBox(height: ms(KioskTokens.spaceM)),
        Text(
          message ?? l10n.memberNotFoundBody(query),
          textAlign: TextAlign.center,
          style: ms
              .text(theme.textTheme.headlineSmall)
              ?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
        ),
        SizedBox(height: ms(KioskTokens.spaceXL)),
        // Primary path: continue as a guest, keeping the number they typed so
        // an SMS receipt can be sent to it.
        SizedBox(
          height: ms.touch(KioskTokens.touchTargetLarge),
          child: FilledButton(
            onPressed: onContinueWithPhone,
            style: FilledButton.styleFrom(
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: ms(KioskTokens.spaceL)),
            ),
            child: Text(
              l10n.memberNotFoundContinuePhone.toUpperCase(),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontSize: ms.font(24),
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
        SizedBox(height: ms(KioskTokens.spaceS)),
        SizedBox(
          height: ms.touch(KioskTokens.touchTargetLarge),
          child: OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: ms(KioskTokens.spaceL)),
              foregroundColor: scheme.primary,
              side: BorderSide(color: scheme.primary, width: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  ms(KioskTokens.radiusLarge),
                ),
              ),
            ),
            child: Text(
              l10n.memberRetry.toUpperCase(),
              style: theme.textTheme.titleLarge?.copyWith(
                color: scheme.primary,
                fontSize: ms.font(24),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
        SizedBox(height: ms(KioskTokens.spaceS)),
        // Tertiary: continue with no number at all (pure guest).
        SizedBox(
          height: ms.touch(KioskTokens.touchTargetLarge),
          child: TextButton(
            onPressed: onSkip,
            child: Text(
              l10n.memberNotFoundContinueGuest.toUpperCase(),
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
