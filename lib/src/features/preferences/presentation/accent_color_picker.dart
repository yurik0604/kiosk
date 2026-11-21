import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/accent_color.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/appearance_controller.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The translated name of [accent].
String accentColorName(AppLocalizations l10n, AccentColor accent) =>
    switch (accent) {
      AccentColor.blue => l10n.appearanceColorBlue,
      AccentColor.black => l10n.appearanceColorBlack,
    };

/// The app's primary color choices side by side, the current one marked. A
/// tap applies it at once (the whole app recolors) and keeps it on this
/// device.
class AccentColorPicker extends ConsumerWidget {
  const AccentColorPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final selected = ref.watch(appearanceControllerProvider);

    return Row(
      children: [
        for (final (i, accent) in AccentColor.values.indexed) ...[
          if (i > 0) const SizedBox(width: KioskTokens.spaceS),
          Expanded(
            child: _ColorOption(
              accent: accent,
              name: accentColorName(l10n, accent),
              selected: accent == selected,
              onTap: () {
                HapticFeedback.selectionClick();
                ref
                    .read(appearanceControllerProvider.notifier)
                    .setAccent(accent);
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// One color choice: its swatch and name, outlined and ticked when selected.
class _ColorOption extends StatelessWidget {
  const _ColorOption({
    required this.accent,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final AccentColor accent;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  static const double _swatchSize = 56;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(KioskTokens.radiusMedium);

    // One node per option — "Black, selected, button" — instead of the
    // card's label and its text both being read out.
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            padding: const EdgeInsets.symmetric(
              vertical: KioskTokens.spaceM,
              horizontal: KioskTokens.spaceS,
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 3 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: _swatchSize,
                  height: _swatchSize,
                  decoration: BoxDecoration(
                    color: accent.swatch,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 32,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(height: KioskTokens.spaceS),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
