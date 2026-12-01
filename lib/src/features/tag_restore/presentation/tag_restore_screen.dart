import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../detacher/domain/detacher_config.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../rfid/domain/reader_status.dart';
import '../data/tag_restore_controller.dart';

/// Staff screen: put detached tags in the bucket, press Start, and every tag
/// carrying the sold mark is restored in one parallel pass — with live counts
/// of the tags detected and restored. Needs the reader connected.
class TagRestoreScreen extends ConsumerWidget {
  const TagRestoreScreen({super.key});

  static const _green = Color(0xFF1F9D55);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final state = ref.watch(tagRestoreControllerProvider);
    final controller = ref.read(tagRestoreControllerProvider.notifier);
    final connected = ref.watch(
      rfidReaderControllerProvider.select((s) => s.status.isConnected),
    );
    final detected = state.items.length;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(title: l10n.restoreTagsTitle),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KioskTokens.spaceL,
                  0,
                  KioskTokens.spaceL,
                  KioskTokens.spaceL,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: KioskTokens.maxContentWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Notice(
                          icon: connected
                              ? Icons.sensors_rounded
                              : Icons.sensors_off_rounded,
                          color: connected ? _green : scheme.error,
                          text: connected
                              ? l10n.restoreTagsReaderConnected
                              : l10n.restoreTagsReaderOffline,
                        ),
                        const SizedBox(height: KioskTokens.spaceS),
                        _Notice(
                          icon: Icons.sell_rounded,
                          color: scheme.primary,
                          text: switch (controller.soldMark) {
                            DetacherSoldMark.firstWord =>
                              l10n.restoreTagsMarkFirstWord,
                            DetacherSoldMark.filterBit =>
                              l10n.restoreTagsMarkFilterBit,
                          },
                          example: switch (controller.soldMark) {
                            DetacherSoldMark.firstWord => 'FFFF… → 3036…',
                            DetacherSoldMark.filterBit => '3016… → 3036…',
                          },
                        ),
                        const SizedBox(height: KioskTokens.spaceL),
                        Text(
                          l10n.restoreTagsIntro,
                          style: text.titleMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: KioskTokens.spaceL),
                        Row(
                          children: [
                            _Counter(
                              label: l10n.restoreTagsRead,
                              value: '${state.tagsSeen}',
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: KioskTokens.spaceS),
                            _Counter(
                              label: l10n.restoreTagsDetected,
                              value: '$detected',
                              color: scheme.primary,
                            ),
                            const SizedBox(width: KioskTokens.spaceS),
                            _Counter(
                              label: l10n.restoreTagsRestored,
                              value: '${state.restoredCount}/$detected',
                              color: _green,
                            ),
                          ],
                        ),
                        const SizedBox(height: KioskTokens.spaceM),
                        _Progress(state: state),
                        const SizedBox(height: KioskTokens.spaceS),
                        _StatusLine(state: state),
                        if (state.items.isNotEmpty) ...[
                          const SizedBox(height: KioskTokens.spaceM),
                          for (final item in state.items) _ItemRow(item: item),
                        ],
                        const SizedBox(height: KioskTokens.spaceL),
                        FilledButton.icon(
                          onPressed: !connected || state.isBusy
                              ? null
                              : () {
                                  HapticFeedback.mediumImpact();
                                  controller.start();
                                },
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              vertical: KioskTokens.spaceM,
                            ),
                            textStyle: text.titleLarge,
                          ),
                          icon: const Icon(Icons.restore_rounded, size: 32),
                          label: Text(
                            state.phase == TagRestorePhase.idle
                                ? l10n.restoreTagsStart
                                : l10n.restoreTagsStartAgain,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Indeterminate while reading the bucket, then restored / detected.
class _Progress extends StatelessWidget {
  const _Progress({required this.state});

  final TagRestoreState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = state.items.length;
    final double? value = switch (state.phase) {
      TagRestorePhase.idle => 0,
      TagRestorePhase.scanning => null,
      _ => total == 0 ? 1 : state.restoredCount / total,
    };
    return LinearProgressIndicator(
      value: value,
      minHeight: 10,
      borderRadius: BorderRadius.circular(8),
      backgroundColor: scheme.surfaceContainerHighest,
      color: state.phase == TagRestorePhase.scanning
          ? scheme.primary
          : TagRestoreScreen._green,
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.state});

  final TagRestoreState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (String? message, Color color) = switch (state.phase) {
      TagRestorePhase.idle => (null, scheme.onSurfaceVariant),
      TagRestorePhase.scanning => (
        l10n.restoreTagsScanning,
        scheme.onSurfaceVariant,
      ),
      TagRestorePhase.restoring => (
        l10n.restoreTagsRestoring(state.items.length),
        scheme.onSurfaceVariant,
      ),
      TagRestorePhase.done when state.items.isEmpty => (
        l10n.restoreTagsNoneFound,
        scheme.onSurfaceVariant,
      ),
      TagRestorePhase.done => (
        l10n.restoreTagsDone(state.restoredCount, state.failedCount),
        state.failedCount == 0 ? TagRestoreScreen._green : scheme.error,
      ),
      TagRestorePhase.failed => (
        l10n.restoreTagsFailed(state.error ?? ''),
        scheme.error,
      ),
    };
    if (message == null) return const SizedBox.shrink();
    return Text(
      message,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: color,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// One sold-marked tag: its EPC before and after the restore — the changed
/// word highlighted — and where it stands.
class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});

  final TagRestoreItem item;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, String label, Color color) = switch (item.status) {
      TagRestoreItemStatus.pending => (
        Icons.hourglass_top_rounded,
        l10n.restoreTagsItemPending,
        scheme.onSurfaceVariant,
      ),
      TagRestoreItemStatus.restored => (
        Icons.check_circle_rounded,
        l10n.restoreTagsItemRestored,
        TagRestoreScreen._green,
      ),
      TagRestoreItemStatus.failed => (
        Icons.error_rounded,
        l10n.restoreTagsItemFailed,
        scheme.error,
      ),
    };
    final message = item.message;
    return Padding(
      padding: const EdgeInsets.only(bottom: KioskTokens.spaceS),
      child: Container(
        padding: const EdgeInsets.all(KioskTokens.spaceM),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _EpcLine(
                    label: l10n.restoreTagsBefore,
                    epc: item.soldEpc,
                    other: item.restoredEpc,
                    highlight: scheme.error,
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: _EpcLine.labelWidth,
                    ),
                    child: Icon(
                      Icons.arrow_downward_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  _EpcLine(
                    label: l10n.restoreTagsAfter,
                    epc: item.restoredEpc,
                    other: item.soldEpc,
                    highlight: TagRestoreScreen._green,
                  ),
                  if (message != null) ...[
                    const SizedBox(height: KioskTokens.spaceXS),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: _EpcLine.labelWidth,
                      ),
                      child: Text(
                        message,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: scheme.error),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: KioskTokens.spaceM),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KioskTokens.spaceS,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Before  FFFF 0396 A816 …" — a label, then the EPC in 4-hex words, always
/// left-to-right; the words that differ from [other] are highlighted.
class _EpcLine extends StatelessWidget {
  const _EpcLine({
    required this.label,
    required this.epc,
    required this.other,
    required this.highlight,
  });

  /// Width of the label column, also the indent of the arrow and message.
  static const double labelWidth = 72;

  final String label;
  final String epc;
  final String other;
  final Color highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mono = Theme.of(context).textTheme.titleMedium?.copyWith(
      fontFamily: 'monospace',
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 0.5,
      color: scheme.onSurfaceVariant,
    );
    final words = [
      for (var i = 0; i < epc.length; i += 4)
        epc.substring(i, i + 4 > epc.length ? epc.length : i + 4),
    ];
    return Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text.rich(
                TextSpan(
                  children: [
                    for (var i = 0; i < words.length; i++) ...[
                      if (i > 0) const TextSpan(text: ' '),
                      _changed(i * 4)
                          ? TextSpan(
                              text: words[i],
                              style: TextStyle(
                                color: highlight,
                                fontWeight: FontWeight.w800,
                                background: Paint()
                                  ..color = highlight.withValues(alpha: 0.14),
                              ),
                            )
                          : TextSpan(text: words[i]),
                    ],
                  ],
                ),
                style: mono,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Whether the 4-hex word at [offset] differs from the other EPC.
  bool _changed(int offset) {
    final end = offset + 4;
    if (end > epc.length || end > other.length) return false;
    return epc.substring(offset, end).toUpperCase() !=
        other.substring(offset, end).toUpperCase();
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(KioskTokens.spaceM),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.text,
    this.example,
  });

  final IconData icon;
  final Color color;
  final String text;

  /// A short EPC example shown beside [text], always left-to-right.
  final String? example;

  @override
  Widget build(BuildContext context) {
    final example = this.example;
    return Container(
      padding: const EdgeInsets.all(KioskTokens.spaceM),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: KioskTokens.spaceS),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (example != null) ...[
            const SizedBox(width: KioskTokens.spaceS),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KioskTokens.spaceS,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
              ),
              child: Text(
                example,
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      child: SizedBox(
        height: 96,
        child: Row(
          children: [
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.arrow_back_rounded),
              color: scheme.onSurfaceVariant,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRoutes.home);
                }
              },
            ),
            const SizedBox(width: KioskTokens.spaceM),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                  height: 1.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
