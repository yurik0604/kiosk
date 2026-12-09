import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'button_label.dart';

/// How long a [showKioskSheet] sheet takes to slide up into place.
const Duration _openDuration = Duration(milliseconds: 220);

/// How long a [showKioskSheet] sheet takes to slide back down.
const Duration _closeDuration = KioskTokens.motionFast;

/// Opens a modal bottom sheet the kiosk way: it appears together with the
/// dimmed background and slides up from the bottom edge (quick, decelerating
/// into place), then drops back down even faster. Pair it with a
/// [KioskSheetFrame] for the standard look.
Future<T?> showKioskSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    sheetAnimationStyle: const AnimationStyle(
      duration: _openDuration,
      curve: Curves.easeOutCubic,
      reverseDuration: _closeDuration,
      reverseCurve: Curves.easeInCubic,
    ),
    builder: builder,
  );
}

/// The standard sheet body: grab bar, a fixed [header], then the [sections]
/// scrolling under it, and a full-width close button pinned at the bottom.
/// It grows with its content up to [maxHeightFactor] of the screen height.
class KioskSheetFrame extends StatelessWidget {
  const KioskSheetFrame({
    super.key,
    required this.header,
    required this.sections,
    required this.closeLabel,
    this.maxHeightFactor = 0.9,
  });

  final Widget header;
  final List<Widget> sections;
  final String closeLabel;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(KioskTokens.radiusLarge),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _DragHandle(),
            header,
            Divider(
              height: 1,
              thickness: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(KioskTokens.spaceL),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < sections.length; i++) ...[
                      if (i > 0) const SizedBox(height: KioskTokens.spaceL),
                      sections[i],
                    ],
                  ],
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                KioskTokens.spaceL,
                KioskTokens.spaceS,
                KioskTokens.spaceL,
                // Clear the system navigation bar.
                MediaQuery.viewPaddingOf(context).bottom + KioskTokens.spaceL,
              ),
              color: scheme.surface,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: ButtonLabel(closeLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sheet header with a [title] (and optional [leading] / [subtitle]) and a
/// close (✕) button at the end. For headers that need more, build your own.
class KioskSheetTitle extends StatelessWidget {
  const KioskSheetTitle({
    super.key,
    required this.title,
    required this.closeTooltip,
    this.leading,
    this.subtitle,
  });

  final String title;
  final String closeTooltip;
  final Widget? leading;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceXS,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: KioskTokens.spaceS),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    style: textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          KioskSheetCloseButton(tooltip: closeTooltip),
        ],
      ),
    );
  }
}

/// The ✕ that closes the sheet it sits in.
class KioskSheetCloseButton extends StatelessWidget {
  const KioskSheetCloseButton({super.key, required this.tooltip});

  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () => Navigator.of(context).pop(),
      tooltip: tooltip,
      iconSize: 32,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      icon: const Icon(Icons.close_rounded),
    );
  }
}

/// The grab bar at the top of the sheet, matching the app's other sheets.
class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 64,
        height: 6,
        margin: const EdgeInsets.symmetric(vertical: KioskTokens.spaceS),
        decoration: BoxDecoration(
          color: Theme.of(
            context,
          ).colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}
