import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format/currency.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../detacher/domain/detacher_config.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../rfid/domain/reader_status.dart';
import '../../catalog/data/variant_fields_provider.dart';
import '../../catalog/domain/catalog_item.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../../session/presentation/product_card.dart' show productFallbackIcon;
import '../data/tag_product.dart';
import '../data/tag_restore_controller.dart';
import '../domain/tag_mark_codec.dart';
import '../../../core/widgets/button_label.dart';

/// Staff screen: put tags in the bucket, press Start, and every tag the [mode]
/// applies to is rewritten in one parallel pass — with live counts of the tags
/// detected and rewritten. Needs the reader connected.
///
/// - [TagMarkMode.restore] (Restore tags): takes the sold mark off detached
///   tags so they can be put back on items.
/// - [TagMarkMode.deactivate] (Deactivate tags): puts the sold mark on,
///   marking the tags as sold; Restore tags undoes it.
class TagRestoreScreen extends ConsumerWidget {
  const TagRestoreScreen({super.key, this.mode = TagMarkMode.restore});

  final TagMarkMode mode;

  static const _green = Color(0xFF1F9D55);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final provider = tagMarkControllerProvider(mode);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final restore = mode == TagMarkMode.restore;
    final connected = ref.watch(
      rfidReaderControllerProvider.select((s) => s.status.isConnected),
    );
    // The tags the pass rewrites (not the ones that don't need it).
    final detected = state.toRewrite.length;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              title: restore ? l10n.restoreTagsTitle : l10n.deactivateTagsTitle,
              trailing: _ReaderStatus(connected: connected),
            ),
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
                          restore
                              ? l10n.restoreTagsIntro
                              : l10n.deactivateTagsIntro,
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
                            // Done / to do: its second number is the tags the
                            // pass writes (no separate "detected" panel).
                            _Counter(
                              label: restore
                                  ? l10n.restoreTagsRestored
                                  : l10n.deactivateTagsDeactivated,
                              value: '${state.rewrittenCount}/$detected',
                              color: _doneColor(mode, scheme),
                            ),
                          ],
                        ),
                        const SizedBox(height: KioskTokens.spaceM),
                        _Progress(state: state, mode: mode),
                        const SizedBox(height: KioskTokens.spaceS),
                        _StatusLine(state: state, mode: mode),
                        if (state.items.isNotEmpty) ...[
                          const SizedBox(height: KioskTokens.spaceM),
                          for (final item in state.items)
                            _ItemRow(item: item, mode: mode),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Start stays at the bottom, in reach, however long the list of
            // tags grows above it.
            _BottomBar(
              child: FilledButton.icon(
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
                icon: Icon(
                  restore ? Icons.restore_rounded : Icons.block_rounded,
                  size: 32,
                ),
                label: ButtonLabel(
                  state.phase == TagRestorePhase.idle
                      ? l10n.restoreTagsStart
                      : l10n.restoreTagsStartAgain,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The screen's action, fixed under the scrolling content: as wide as the
/// content above it, on the page's surface with a hairline on top.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KioskTokens.spaceL,
          KioskTokens.spaceM,
          KioskTokens.spaceL,
          KioskTokens.spaceM,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: KioskTokens.maxContentWidth,
            ),
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      ),
    );
  }
}

/// Indeterminate while reading the bucket, then restored / detected.
class _Progress extends StatelessWidget {
  const _Progress({required this.state, required this.mode});

  final TagRestoreState state;
  final TagMarkMode mode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = state.toRewrite.length;
    final double? value = switch (state.phase) {
      TagRestorePhase.idle => 0,
      TagRestorePhase.scanning => null,
      _ => total == 0 ? 1 : state.rewrittenCount / total,
    };
    return LinearProgressIndicator(
      value: value,
      minHeight: 10,
      borderRadius: BorderRadius.circular(8),
      backgroundColor: scheme.surfaceContainerHighest,
      color: state.phase == TagRestorePhase.scanning
          ? scheme.primary
          : _doneColor(mode, scheme),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.state, required this.mode});

  final TagRestoreState state;
  final TagMarkMode mode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final restore = mode == TagMarkMode.restore;
    final (String? message, Color color) = switch (state.phase) {
      TagRestorePhase.idle => (null, scheme.onSurfaceVariant),
      TagRestorePhase.scanning => (
        l10n.restoreTagsScanning,
        scheme.onSurfaceVariant,
      ),
      TagRestorePhase.rewriting => (
        restore
            ? l10n.restoreTagsRestoring(state.toRewrite.length)
            : l10n.deactivateTagsDeactivating(state.toRewrite.length),
        scheme.onSurfaceVariant,
      ),
      TagRestorePhase.done when state.toRewrite.isEmpty => (
        restore ? l10n.restoreTagsNoneFound : l10n.deactivateTagsNoneFound,
        scheme.onSurfaceVariant,
      ),
      TagRestorePhase.done => (
        restore
            ? l10n.restoreTagsDone(state.rewrittenCount, state.failedCount)
            : l10n.deactivateTagsDone(state.rewrittenCount, state.failedCount),
        state.failedCount == 0 ? _doneColor(mode, scheme) : scheme.error,
      ),
      TagRestorePhase.failed => (
        restore
            ? l10n.restoreTagsFailed(state.error ?? '')
            : l10n.deactivateTagsFailed(state.error ?? ''),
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

/// One tag of the pass, shown as the cart shows a product: its photo down the
/// start side, then the model, name, size and color chips and the price, with
/// the tag's EPC before and after in small print under them (the changed word
/// highlighted: the sold mark in red, the item's own word in green). Where it
/// stands is a round badge in the card's top corner: a check once rewritten,
/// a cross when it failed.
///
/// The product comes from the tag's own EPC (without the sold mark), decoded by
/// the cart's pipeline: on Deactivate as soon as the tag is read; on Restore
/// only once the tag holds that EPC again — until then the card shows
/// placeholders.
class _ItemRow extends ConsumerWidget {
  const _ItemRow({required this.item, required this.mode});

  final TagRestoreItem item;
  final TagMarkMode mode;

  static const double _imageWidth = 140;
  static const double _badgeSize = 36;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final restore = mode == TagMarkMode.restore;
    final awaitingRestore =
        restore && item.status != TagRestoreItemStatus.rewritten;
    final lookup = awaitingRestore
        ? null
        : ref.watch(
            tagProductProvider(
              item.productEpc ?? (restore ? item.toEpc : item.fromEpc),
            ),
          );
    // Placeholders until there is something to show: the restore still to
    // succeed, or the lookup still running.
    final loading = lookup == null || lookup.isLoading;
    final product = lookup?.value;
    final (Color color, String statusLabel) = switch (item.status) {
      TagRestoreItemStatus.pending => (
        scheme.onSurfaceVariant,
        l10n.restoreTagsItemPending,
      ),
      // The tag's state: green — active again; red — marked sold.
      TagRestoreItemStatus.rewritten => (
        restore ? TagRestoreScreen._green : scheme.error,
        restore ? l10n.restoreTagsItemRestored : l10n.deactivateTagsDeactivated,
      ),
      TagRestoreItemStatus.failed => (scheme.error, l10n.restoreTagsItemFailed),
      TagRestoreItemStatus.alreadyDeactivated => (
        scheme.error,
        l10n.deactivateTagsAlreadyDeactivated,
      ),
      TagRestoreItemStatus.cannotDeactivate => (
        scheme.error,
        l10n.deactivateTagsCannotDeactivate,
      ),
    };
    final message = item.message;
    final leftAsIs = item.isLeftAsIs;

    return Padding(
      padding: const EdgeInsets.only(bottom: KioskTokens.spaceS),
      child: Stack(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Material(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
              clipBehavior: Clip.antiAlias,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: _imageWidth,
                      child: _TagProductImage(
                        product: product,
                        placeholder: loading,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        // The full width up to the card's edge (the price sits
                        // there, as in the cart); only the top rows leave room
                        // for the status badge.
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          KioskTokens.spaceM,
                          KioskTokens.spaceS,
                          KioskTokens.spaceM,
                          KioskTokens.spaceS,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (loading)
                              const _ProductPlaceholder()
                            else if (product != null)
                              _ProductInfo(product: product)
                            else
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: _badgeRoom,
                                ),
                                child: Text(
                                  l10n.restoreTagsUnknownItem,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            const SizedBox(height: KioskTokens.spaceS),
                            if (leftAsIs) ...[
                              // Left as it is: one EPC, and why.
                              _EpcLine(
                                label: 'EPC',
                                epc: item.fromEpc,
                                other: item.fromEpc,
                                highlight: scheme.error,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                statusLabel,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ] else ...[
                              _EpcLine(
                                label: l10n.restoreTagsBefore,
                                epc: item.fromEpc,
                                other: item.toEpc,
                                highlight: restore
                                    ? scheme.error
                                    : TagRestoreScreen._green,
                              ),
                              _EpcLine(
                                label: l10n.restoreTagsAfter,
                                epc: item.toEpc,
                                other: item.fromEpc,
                                highlight: restore
                                    ? TagRestoreScreen._green
                                    : scheme.error,
                              ),
                            ],
                            if (message != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                message,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: KioskTokens.spaceS,
            end: KioskTokens.spaceS,
            child: _StatusBadge(
              status: item.status,
              mode: mode,
              color: color,
              label: statusLabel,
              size: _badgeSize,
            ),
          ),
        ],
      ),
    );
  }
}

/// The product as the cart card shows it: the model code, the name, size and
/// color chips, and the price.
class _ProductInfo extends ConsumerWidget {
  const _ProductInfo({required this.product});

  final CatalogItem product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final money = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );
    final variantFields = ref.watch(variantFieldsProvider);
    final chips = [
      product.sizeText(variantFields),
      product.colorText(variantFields),
    ].where((chip) => chip.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The model and name share their row with the status badge.
        Padding(
          padding: const EdgeInsetsDirectional.only(end: _badgeRoom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (product.model.isNotEmpty)
                Text(
                  product.model,
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.secondary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.2,
                  ),
                ),
              Text(
                product.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: KioskTokens.spaceXS),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: KioskTokens.spaceXS,
                runSpacing: 4,
                children: [for (final chip in chips) _DetailChip(label: chip)],
              ),
            ),
            if (product.price > 0) ...[
              const SizedBox(width: KioskTokens.spaceS),
              Currency.amount(
                money.format(product.price),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Grey bars where the model, name, chips and price will be.
class _ProductPlaceholder extends StatelessWidget {
  const _ProductPlaceholder();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bar(72, 12),
        const SizedBox(height: 10),
        bar(220, 22),
        const SizedBox(height: 12),
        Row(
          children: [
            bar(56, 22),
            const SizedBox(width: KioskTokens.spaceXS),
            bar(72, 22),
            const Spacer(),
            bar(72, 22),
          ],
        ),
      ],
    );
  }
}

/// The product's photo filling the card's image column; the category's icon
/// on the neutral placeholder when there is no photo, a tag icon when the
/// product is unknown — and just the placeholder while it isn't known yet.
class _TagProductImage extends StatelessWidget {
  const _TagProductImage({required this.product, required this.placeholder});

  final CatalogItem? product;
  final bool placeholder;

  @override
  Widget build(BuildContext context) {
    final product = this.product;
    if (placeholder) {
      return const ColoredBox(color: KioskTokens.imagePlaceholder);
    }
    final fallback = Center(
      child: Icon(
        product == null
            ? Icons.sell_outlined
            : productFallbackIcon(product.category, product.subCategory),
        size: 48,
        color: KioskTokens.imagePlaceholderIcon,
      ),
    );
    return ColoredBox(
      color: KioskTokens.imagePlaceholder,
      child: product == null || product.imgUrl.isEmpty
          ? fallback
          : Image.network(
              product.imgUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// Where a tag stands, as a round badge, its color the tag's state: a green
/// check once restored, a red ⊘ once deactivated (as the Deactivate button),
/// a red cross when the write failed, a red minus when it was deactivated
/// already, a red ! when it can't be deactivated, a small spinner while it
/// waits. The label is its tooltip and
/// what screen readers say.
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.status,
    required this.mode,
    required this.color,
    required this.label,
    required this.size,
  });

  final TagRestoreItemStatus status;
  final TagMarkMode mode;
  final Color color;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pending = status == TagRestoreItemStatus.pending;
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: pending ? scheme.surfaceContainerHighest : color,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.surface, width: 3),
          ),
          alignment: Alignment.center,
          child: pending
              ? SizedBox(
                  width: size / 2,
                  height: size / 2,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: color,
                  ),
                )
              : Icon(
                  switch (status) {
                    TagRestoreItemStatus.rewritten =>
                      mode == TagMarkMode.restore
                          ? Icons.check_rounded
                          : Icons.block_rounded,
                    TagRestoreItemStatus.alreadyDeactivated =>
                      Icons.remove_rounded,
                    TagRestoreItemStatus.cannotDeactivate =>
                      Icons.priority_high_rounded,
                    _ => Icons.close_rounded,
                  },
                  size: size * 0.6,
                  color: Colors.white,
                ),
        ),
      ),
    );
  }
}

class _EpcLine extends StatelessWidget {
  const _EpcLine({
    required this.label,
    required this.epc,
    required this.other,
    required this.highlight,
  });

  /// Width of the label column.
  static const double labelWidth = 52;

  final String label;
  final String epc;
  final String other;
  final Color highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Reference detail: small and quiet under the product.
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 0.3,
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
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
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
  const _Header({required this.title, this.trailing});

  final String title;

  /// On the end edge, e.g. the reader's status.
  final Widget? trailing;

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
            Expanded(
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
            if (trailing case final trailing?) ...[
              const SizedBox(width: KioskTokens.spaceM),
              trailing,
            ],
          ],
        ),
      ),
    );
  }
}

/// The reader's state as a pill in the header: a green dot when it is
/// connected, red when not — what to do then is in the tooltip (long press).
class _ReaderStatus extends StatelessWidget {
  const _ReaderStatus({required this.connected});

  final bool connected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final color = connected ? TagRestoreScreen._green : scheme.error;
    final label = connected
        ? l10n.restoreTagsReaderConnected
        : l10n.restoreTagsReaderNotConnected;
    return Tooltip(
      message: connected ? label : l10n.restoreTagsReaderOffline,
      triggerMode: TooltipTriggerMode.tap,
      child: Semantics(
        label: connected ? label : l10n.restoreTagsReaderOffline,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KioskTokens.spaceS,
              vertical: KioskTokens.spaceXS,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  connected ? Icons.sensors_rounded : Icons.sensors_off_rounded,
                  size: 22,
                  color: color,
                ),
                const SizedBox(width: KioskTokens.spaceXS),
                Text(
                  label,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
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

/// Room the card's top rows leave on the end side for the status badge (its
/// size, a gap, and its inset from the card's edge less the body's padding).
const double _badgeRoom = 36 + KioskTokens.spaceXS;

/// A finished rewrite's color: green for tags made reusable again, the
/// primary color for tags marked sold.
Color _doneColor(TagMarkMode mode, ColorScheme scheme) =>
    mode == TagMarkMode.restore ? TagRestoreScreen._green : scheme.primary;
