import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Switches between the views of a modal (keyed by their `key`) with
/// Material's "fade through": the old view fades out quickly, the modal glides
/// to the new view's size, then the new view fades and scales in. The two
/// views are never half-visible over each other, and the modal never snaps to
/// a new height.
class FadeThroughSwitcher extends StatelessWidget {
  const FadeThroughSwitcher({
    super.key,
    required this.child,
    this.alignment = Alignment.center,
  });

  /// The current view; give each view its own key.
  final Widget child;

  /// Where views sit while the modal resizes around them.
  final AlignmentGeometry alignment;

  static const Duration duration = Duration(milliseconds: 450);

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: KioskTokens.motionMedium,
      curve: Curves.easeInOutCubic,
      alignment: alignment,
      child: AnimatedSwitcher(
        duration: duration,
        transitionBuilder: (child, animation) =>
            _FadeThrough(animation: animation, child: child),
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: alignment,
          children: [...previousChildren, ?currentChild],
        ),
        child: child,
      ),
    );
  }
}

class _FadeThrough extends StatelessWidget {
  const _FadeThrough({required this.animation, required this.child});

  /// The share of [FadeThroughSwitcher.duration] the old view takes to fade
  /// out.
  static const double _outShare = 0.3;

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        final leaving =
            animation.status == AnimationStatus.reverse ||
            animation.status == AnimationStatus.dismissed;
        if (leaving) {
          // Runs 1 → 0: gone once it reaches 1 - _outShare. A faded-out view
          // leaves the layout at once, so the modal starts resizing to the new
          // one straight away.
          final opacity = Curves.easeIn.transform(
            ((t - (1 - _outShare)) / _outShare).clamp(0.0, 1.0),
          );
          if (opacity == 0) return const SizedBox.shrink();
          return Opacity(opacity: opacity, child: child);
        }
        final enter = Curves.easeOutCubic.transform(
          ((t - _outShare) / (1 - _outShare)).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: enter,
          child: Transform.scale(scale: 0.92 + 0.08 * enter, child: child),
        );
      },
    );
  }
}
