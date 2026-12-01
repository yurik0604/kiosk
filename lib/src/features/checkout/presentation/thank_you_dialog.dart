import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The post-sale thank-you. [showTakeItems] adds the green "you can now take
/// your items from the basket" confirmation — off when the items already left
/// the basket (e.g. the shopper detached their hard tags).
Future<void> showThankYouDialog({
  required BuildContext context,
  Duration autoClose = const Duration(seconds: 10),
  bool showTakeItems = true,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'thank-you',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (ctx, _, _) =>
        _ThankYouDialog(autoClose: autoClose, showTakeItems: showTakeItems),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _ThankYouDialog extends StatefulWidget {
  const _ThankYouDialog({required this.autoClose, required this.showTakeItems});

  final Duration autoClose;
  final bool showTakeItems;

  @override
  State<_ThankYouDialog> createState() => _ThankYouDialogState();
}

class _ThankYouDialogState extends State<_ThankYouDialog>
    with TickerProviderStateMixin {
  static const Color _heartRed = Color(0xFFE53950);

  late final AnimationController _entry;
  late final AnimationController _shimmer;
  Timer? _autoCloseTimer;

  @override
  void initState() {
    super.initState();
    _entry = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _shimmer = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
    _autoCloseTimer = Timer(widget.autoClose, () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    _entry.dispose();
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The heart badge is always a warm red, whatever the primary colour (a
    // black primary would make it look sombre).
    const heartColor = _heartRed;
    final heartColorDark =
        Color.lerp(_heartRed, Colors.black, 0.25) ?? _heartRed;
    final l10n = AppLocalizations.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceM,
        vertical: KioskTokens.spaceL,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(
            KioskTokens.spaceXL,
            KioskTokens.spaceXXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
          ),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 40,
                spreadRadius: -4,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 220,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_entry, _shimmer]),
                  builder: (context, _) {
                    final ring = Curves.easeOutCubic
                        .transform((_entry.value * 1.3).clamp(0.0, 1.0));
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        for (var i = 0; i < 3; i++)
                          _Ripple(
                            progress: ((_shimmer.value + i / 3) % 1),
                            color: heartColor,
                          ),
                        Transform.scale(
                          scale: 0.85 + 0.15 * ring,
                          child: Container(
                            width: 180,
                            height: 180,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: heartColor.withValues(alpha: 0.12),
                            ),
                          ),
                        ),
                        Transform.scale(
                          scale: ring,
                          child: Container(
                            width: 140,
                            height: 140,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [heartColor, heartColorDark],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: heartColor.withValues(alpha: 0.50),
                                  blurRadius: 36,
                                  spreadRadius: 4,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.favorite_rounded,
                              size: 64,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        for (var i = 0; i < 10; i++)
                          _Sparkle(
                            angle: (i / 10) * 2 * math.pi,
                            progress: ring,
                            color: scheme.tertiary,
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXL),
              Text(
                l10n.thankYouTitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.displayLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                      letterSpacing: -1.4,
                      fontSize: 80,
                      height: 1.0,
                    ),
              ),
              const SizedBox(height: KioskTokens.spaceM),
              Text(
                l10n.thankYouBody,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                      height: 1.35,
                      fontSize: 30,
                    ),
              ),
              // Notable success confirmation, in green text (no card), animated
              // in shortly after the header lands: the process is done and the
              // shopper may now take their items from the basket.
              if (widget.showTakeItems) ...[
                const SizedBox(height: KioskTokens.spaceL),
                _SuccessPanel(
                  animation: _entry,
                  message: l10n.thankYouTakeItems,
                ),
              ],
              const SizedBox(height: KioskTokens.spaceXL),
              // Finish button doubles as the auto-close countdown: the shopper
              // can dismiss immediately, or it closes itself when time runs out.
              _FinishButton(
                duration: widget.autoClose,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The green "all done — take your items" success message. Plain green text
/// (no card); scales and fades in over the tail of [animation] so it lands just
/// after the header.
class _SuccessPanel extends StatelessWidget {
  const _SuccessPanel({required this.animation, required this.message});

  final Animation<double> animation;
  final String message;

  // A brand-neutral success green that reads well in light and dark.
  static const Color _green = Color(0xFF2E9E5B);

  @override
  Widget build(BuildContext context) {
    // Play only over the last 40% of the entry animation.
    final reveal = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.6, 1, curve: Curves.easeOutBack),
    );
    return AnimatedBuilder(
      animation: reveal,
      builder: (context, child) {
        final t = reveal.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: 0.85 + 0.15 * t,
            child: child,
          ),
        );
      },
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: _green,
              fontWeight: FontWeight.w800,
              height: 1.35,
            ),
      ),
    );
  }
}

class _Ripple extends StatelessWidget {
  const _Ripple({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final size = 120 + 160 * progress;
    final opacity = (1 - progress).clamp(0.0, 1.0) * 0.35;
    return Opacity(
      opacity: opacity,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2),
        ),
      ),
    );
  }
}

class _Sparkle extends StatelessWidget {
  const _Sparkle({
    required this.angle,
    required this.progress,
    required this.color,
  });

  final double angle;
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final distance = 90 + 40 * progress;
    final dx = math.cos(angle) * distance;
    final dy = math.sin(angle) * distance;
    final opacity = (1 - progress).clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset(dx, dy),
      child: Opacity(
        opacity: opacity,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// A full-width "Finish" button that closes the dialog immediately, labelled
/// with a live countdown so the shopper knows it will also close on its own.
class _FinishButton extends StatefulWidget {
  const _FinishButton({required this.duration, required this.onPressed});

  final Duration duration;
  final VoidCallback onPressed;

  @override
  State<_FinishButton> createState() => _FinishButtonState();
}

class _FinishButtonState extends State<_FinishButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = AnimationController(vsync: this, duration: widget.duration)
      ..forward();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: widget.onPressed,
        style: FilledButton.styleFrom(
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: KioskTokens.spaceL),
        ),
        child: AnimatedBuilder(
          animation: _ticker,
          builder: (context, _) {
            final remaining = (widget.duration.inMilliseconds *
                    (1 - _ticker.value) /
                    1000)
                .ceil()
                .clamp(0, widget.duration.inSeconds);
            final label = remaining > 0
                ? '${l10n.thankYouFinish.toUpperCase()}  ·  $remaining'
                : l10n.thankYouFinish.toUpperCase();
            return Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
            );
          },
        ),
      ),
    );
  }
}
