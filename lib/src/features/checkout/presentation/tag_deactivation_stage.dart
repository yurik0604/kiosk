import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../../session/data/session_controller.dart';
import '../data/deactivation_controller.dart';

/// A tag that failed to deactivate, resolved to human-facing product info so the
/// staff-facing list shows the product image + name + barcode instead of a raw
/// EPC.
class _FailedItem {
  const _FailedItem({
    required this.name,
    required this.barcode,
    required this.epc,
    this.imgUrl = '',
    this.colorHex = '',
  });

  final String name;
  final String barcode;
  final String epc;

  /// Product image URL (empty ⇒ fall back to a color swatch / tag icon).
  final String imgUrl;

  /// Product color hex (for the image fallback background).
  final String colorHex;
}

/// The post-payment "deactivate your tags" step shown inside the payment modal.
///
/// Retail best practice is to deactivate security tags ONLY after payment is
/// confirmed (so an unpaid basket still alarms at the exit). While the writes
/// run, the shopper is told to keep the items in place; only once every tag is
/// deactivated do we show "you can take your items". Failures are surfaced so a
/// staff member can help rather than the shopper walking into an alarming gate.
class TagDeactivationStage extends ConsumerWidget {
  const TagDeactivationStage({super.key, required this.onDone});

  /// Invoked when the shopper acknowledges completion (or chooses to continue
  /// past a failure) — the parent closes the payment modal.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(deactivationControllerProvider);

    switch (state.phase) {
      case DeactivationPhase.idle:
      case DeactivationPhase.running:
        return _RunningView(
          // Title is the firm "do not remove the items" instruction; the body
          // explains why (tags are being deactivated).
          title: l10n.deactivationDoNotRemove,
          body: l10n.deactivationRunningBody,
        );
      case DeactivationPhase.done:
        // Success auto-closes the modal (handled by a listener in the payment
        // dialog) — no "all set" screen with a Done button. Render the neutral
        // running view for the one frame before the close lands, so there's no
        // flash of a success screen.
        return _RunningView(
          title: l10n.deactivationDoNotRemove,
          body: l10n.deactivationRunningBody,
        );
      case DeactivationPhase.partial:
        return _ProblemView(
          // Count goes in the TITLE to emphasize how many need attention; the
          // body is now just the instruction.
          title: l10n.deactivationPartialTitle(state.failedCount),
          body: l10n.deactivationPartialBody,
          failedItems: _resolveFailedItems(ref, state.failedEpcs),
          retryLabel: l10n.deactivationRetry,
          continueLabel: l10n.deactivationContinueAnyway,
          onRetry: () =>
              ref.read(deactivationControllerProvider.notifier).retryFailed(),
          onContinue: onDone,
        );
      case DeactivationPhase.failed:
        return _ProblemView(
          title: l10n.deactivationFailedTitle,
          body: l10n.deactivationFailedBody,
          failedItems: const [],
          retryLabel: l10n.deactivationRetry,
          continueLabel: l10n.deactivationContinueAnyway,
          onRetry: () =>
              ref.read(deactivationControllerProvider.notifier).run(),
          onContinue: onDone,
        );
    }
  }

  /// Map each failed EPC back to its cart line so the list shows the product
  /// name + barcode (staff-friendly) rather than a raw hex EPC. Falls back to
  /// the EPC as the name if the line can't be found.
  List<_FailedItem> _resolveFailedItems(WidgetRef ref, List<String> epcs) {
    final items = ref.read(sessionControllerProvider).items;
    return epcs.map((epc) {
      final line = items
          .where((i) => i.epc?.toUpperCase() == epc.toUpperCase())
          .firstOrNull;
      final product = line?.item;
      // CatalogItem.name is the display name (e.g. "Beach flip-flops").
      final name = (product?.name ?? '').trim();
      return _FailedItem(
        name: name.isEmpty ? epc : name,
        barcode: product?.barcode ?? '',
        epc: epc,
        imgUrl: product?.imgUrl ?? '',
        colorHex: product?.colorHex ?? '',
      );
    }).toList();
  }
}

/// "Deactivating… keep your items in place" — a busy state with a pulsing shield.
class _RunningView extends StatefulWidget {
  const _RunningView({required this.title, required this.body});

  final String title;
  final String body;

  @override
  State<_RunningView> createState() => _RunningViewState();
}

class _RunningViewState extends State<_RunningView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Size to content and align to the top so the hand sits near the modal's top
    // border (a centered fixed-height column floated it too far down).
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
          // Top icon: a pulsing HAND — the "stop / do not remove" cue, tinted to
          // the error color so it reads as a firm instruction, not decoration.
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              final glow = 0.15 + 0.20 * _pulse.value;
              return Container(
                width: 140,
                height: 140,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.errorContainer,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.error.withValues(alpha: glow),
                      blurRadius: 40,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: child,
              );
            },
            // The hand glyph sits right-of-centre and slightly high within its
            // bounding box, so box-centring looks shifted right/up — nudge it
            // left and down a few px to look optically centred in the circle.
            child: Transform.translate(
              offset: const Offset(-4, 3),
              child: Icon(
                Icons.pan_tool_rounded,
                size: 68,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          const SizedBox(height: KioskTokens.spaceL),
          // Title: the "do not remove the items" instruction itself.
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: KioskTokens.spaceL),
            child: Text(
              widget.title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
          const SizedBox(height: KioskTokens.spaceS),
          // Subtitle: the description of what's happening.
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: KioskTokens.spaceL),
            child: Text(
              widget.body,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
            ),
          ),
          const SizedBox(height: KioskTokens.spaceXL),
          SizedBox(
            width: 200,
            child: LinearProgressIndicator(
              borderRadius: BorderRadius.circular(8),
              minHeight: 6,
              backgroundColor: scheme.surfaceContainerHighest,
              color: scheme.primary,
            ),
          ),
        ],
    );
  }
}

/// Partial/failed state: warn, list the tags needing staff help, and offer a
/// retry plus a "continue" escape so a stuck reader never traps the shopper.
class _ProblemView extends StatelessWidget {
  const _ProblemView({
    required this.title,
    required this.body,
    required this.failedItems,
    required this.retryLabel,
    required this.continueLabel,
    required this.onRetry,
    required this.onContinue,
  });

  final String title;
  final String body;
  final List<_FailedItem> failedItems;
  final String retryLabel;
  final String continueLabel;
  final VoidCallback onRetry;
  final VoidCallback onContinue;

  /// Height of one failed-item row (image + two text lines + vertical padding).
  static const double _rowHeight = 72;

  /// Show up to this many rows before the list starts scrolling. Sized so the
  /// modal grows to fit small lists but never runs off a kiosk screen.
  static const int _maxVisibleRows = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The list box fits its rows up to [_maxVisibleRows], then scrolls. Sizing
    // the list directly (rather than the whole modal) lets the surrounding
    // Column size to content, so the header/buttons never squeeze the list.
    final visibleRows = failedItems.length.clamp(0, _maxVisibleRows);
    final listHeight = visibleRows * _rowHeight;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 120,
          height: 120,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.errorContainer,
          ),
          child: Icon(
            Icons.warning_amber_rounded,
            size: 68,
            color: scheme.onErrorContainer,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.error,
              ),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceL),
          child: Text(
            body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
          ),
        ),
        if (failedItems.isNotEmpty) ...[
          const SizedBox(height: KioskTokens.spaceM),
          // Full content width — no extra horizontal margin — so the list's
          // edges line up with the button row below it.
          Container(
            width: double.infinity,
            height: listHeight,
            padding: const EdgeInsets.symmetric(
              horizontal: KioskTokens.spaceM,
            ),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
            ),
            child: ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: failedItems.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
              itemBuilder: (context, i) =>
                  _FailedItemRow(item: failedItems[i]),
            ),
          ),
        ],
        const SizedBox(height: KioskTokens.spaceL),
        Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onContinue,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: KioskTokens.spaceM,
                    ),
                  ),
                  child: Text(continueLabel),
                ),
              ),
              const SizedBox(width: KioskTokens.spaceS),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    onRetry();
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: KioskTokens.spaceM,
                    ),
                  ),
                  child: Text(retryLabel),
                ),
              ),
            ],
          ),
        ],
      );
  }
}

/// One row in the failed-items list: the product image on the trailing side,
/// then the product name + barcode. Falls back to a color swatch / tag icon
/// when the item has no image.
class _FailedItemRow extends StatelessWidget {
  const _FailedItemRow({required this.item});

  final _FailedItem item;

  static const double _thumb = 48;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceS,
        vertical: KioskTokens.spaceS,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                ),
                if (item.barcode.isNotEmpty)
                  Text(
                    item.barcode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: KioskTokens.spaceM),
          _ItemThumb(item: item, size: _thumb),
        ],
      ),
    );
  }
}

/// The product thumbnail: network image when available, otherwise a color-swatch
/// square with a tag glyph. Mirrors the checkout screen's thumbnail treatment.
class _ItemThumb extends StatelessWidget {
  const _ItemThumb({required this.item, required this.size});

  final _FailedItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color fallback;
    try {
      final hex = item.colorHex.replaceFirst('#', '');
      fallback = hex.length == 6
          ? Color(int.parse('FF$hex', radix: 16))
          : scheme.surfaceContainerHigh;
    } catch (_) {
      fallback = scheme.surfaceContainerHigh;
    }
    final radius = BorderRadius.circular(size / 4);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(borderRadius: radius, color: fallback),
      clipBehavior: Clip.antiAlias,
      child: item.imgUrl.isNotEmpty
          ? Image.network(
              item.imgUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallbackGlyph(scheme),
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : _fallbackGlyph(scheme),
            )
          : _fallbackGlyph(scheme),
    );
  }

  Widget _fallbackGlyph(ColorScheme scheme) => Center(
        child: Icon(
          Icons.sell_outlined,
          size: size * 0.42,
          color: scheme.error,
        ),
      );
}
