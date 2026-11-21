import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A titled block of a details sheet: a small caps [title] above its [child]
/// (usually an [InfoTable]).
class InfoSection extends StatelessWidget {
  const InfoSection({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title.toUpperCase(),
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: scheme.secondary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.0,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceXS),
        child,
      ],
    );
  }
}

/// One label ↔ value line of an [InfoTable].
class InfoRowData {
  const InfoRowData(
    this.label,
    this.value, {
    this.ltr = false,
    this.swatch,
    this.valueColor,
  });

  final String label;
  final String value;

  /// Codes and numbers: always laid out left-to-right, so an RTL UI can't
  /// reorder something like `BAG-001`.
  final bool ltr;

  /// A color dot shown before the value (e.g. a color attribute).
  final Color? swatch;

  /// Overrides the value's color, e.g. to flag a setting worth a look.
  final Color? valueColor;
}

/// Label ↔ value rows in a rounded card, matching the catalog sync modal.
class InfoTable extends StatelessWidget {
  const InfoTable({super.key, required this.rows});

  final List<InfoRowData> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
            _InfoRow(row: rows[i]),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.row});

  final InfoRowData row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.titleMedium;
    final value = row.value.isEmpty ? '—' : row.value;
    // Values hug the row's trailing edge. Spelled out physically because an
    // LTR-forced code would otherwise read `end` as its own (right) edge.
    final trailing = Directionality.of(context) == TextDirection.rtl
        ? TextAlign.left
        : TextAlign.right;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceM,
        vertical: KioskTokens.spaceS,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              row.label,
              style: style?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: KioskTokens.spaceM),
          if (row.swatch != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: row.swatch,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.outlineVariant),
                ),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceXS),
          ],
          Flexible(
            flex: 2,
            child: Text(
              value,
              textAlign: trailing,
              textDirection: row.ltr ? TextDirection.ltr : null,
              style: style?.copyWith(
                color: row.valueColor ?? scheme.onSurface,
                fontWeight: FontWeight.w700,
                fontFeatures: row.ltr
                    ? const [FontFeature.tabularFigures()]
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
