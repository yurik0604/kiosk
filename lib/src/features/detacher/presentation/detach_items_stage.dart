import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/idle_timeout_detector.dart';
import '../../../core/widgets/idle_warning_dialog.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/data/variant_fields_provider.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../../catalog/domain/variant_fields.dart';
import '../../session/data/session_controller.dart';
import '../../session/domain/cart_item.dart';
import '../data/detach_controller.dart';
import '../domain/detacher.dart';
import 'unpaid_tag_dialog.dart';
import '../../../core/widgets/button_label.dart';

/// The last post-sale step, shown inside the payment modal after the receipt:
/// the shopper puts each paid, hard-tagged item on the detacher, one at a
/// time, and watches its tag release.
///
/// The shopper ends the step with "I'm done" — even once every tag is off it
/// stays open, so a tag that didn't come off can be tried again. The payment
/// dialog closes on [DetachPhase.done].
///
/// An unpaid item put on the detacher pops up [showUnpaidTagDialog] over the
/// modal — once per item.
///
/// With no activity for [idleTimeout] — no touch, and no tag released or
/// retried on the detacher — the same "Are you still there?" countdown as the
/// other screens comes up; left unanswered, it ends the step.
class DetachItemsStage extends ConsumerStatefulWidget {
  const DetachItemsStage({super.key});

  @override
  ConsumerState<DetachItemsStage> createState() => _DetachItemsStageState();
}

class _DetachItemsStageState extends ConsumerState<DetachItemsStage> {
  /// Same as the cart and payment screens.
  static const Duration idleTimeout = Duration(minutes: 1);

  /// Unpaid tags already called out this session.
  final Set<String> _announced = {};
  bool _dialogOpen = false;
  bool _idleWarningOpen = false;

  Future<void> _onIdle() async {
    if (_idleWarningOpen) return;
    setState(() => _idleWarningOpen = true);
    final l10n = AppLocalizations.of(context);
    try {
      final stay = await showIdleWarningDialog(
        context,
        body: l10n.detachIdleBody,
        cta: l10n.detachIdleCta,
      );
      if (!stay && mounted) {
        await ref.read(detachControllerProvider.notifier).finish();
      }
    } finally {
      if (mounted) setState(() => _idleWarningOpen = false);
    }
  }

  /// Changes whenever the detacher reports something the shopper did.
  static Object _detacherActivity(DetachState state) => (
    state.releasedCount,
    state.items.fold<int>(0, (sum, i) => sum + i.retries),
    state.unexpected.length,
  );

  void _onUnexpected(DetachState? prev, DetachState next) {
    if (next.phase == DetachPhase.preparing) _announced.clear();
    final fresh = next.unexpected
        .map((e) => e.toUpperCase())
        .where(_announced.add)
        .toList();
    if (fresh.isEmpty || next.phase != DetachPhase.detaching || _dialogOpen) {
      return;
    }
    setState(() => _dialogOpen = true);
    showUnpaidTagDialog(context).whenComplete(() {
      if (mounted) setState(() => _dialogOpen = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen<DetachState>(detachControllerProvider, _onUnexpected);
    final state = ref.watch(detachControllerProvider);
    final controller = ref.read(detachControllerProvider.notifier);

    switch (state.phase) {
      case DetachPhase.idle:
      case DetachPhase.preparing:
        return _PreparingView(
          title: l10n.detachPreparingTitle,
          body: l10n.detachPreparingBody,
        );
      case DetachPhase.detaching:
      case DetachPhase.finishing:
      case DetachPhase.done:
        final detaching = state.phase == DetachPhase.detaching;
        return IdleTimeoutDetector(
          // A popup over the step owns the screen while it's up.
          enabled: detaching && !_dialogOpen && !_idleWarningOpen,
          timeout: idleTimeout,
          activity: _detacherActivity(state),
          onTimeout: _onIdle,
          child: _DetachingView(
            state: state,
            lines: _resolveLines(state),
            finishing: !detaching,
            onFinish: controller.finish,
          ),
        );
      case DetachPhase.failed:
        return _FailedView(
          title: l10n.detachFailedTitle,
          body: l10n.detachFailedBody,
          retryLabel: l10n.detachRetry,
          skipLabel: l10n.detachSkip,
          onRetry: controller.retry,
          onSkip: controller.skip,
        );
    }
  }

  /// Each hard-tagged paid item, resolved to its cart line for display.
  List<_Line> _resolveLines(DetachState state) {
    final cart = ref.read(sessionControllerProvider).items;
    final variantFields = ref.read(variantFieldsProvider);
    return [
      for (final item in state.hardTagItems)
        _lineFor(item, state.cartEpcFor(item.epc), cart, variantFields),
    ];
  }

  /// [item] shown with the product of the cart line added under [cartEpc];
  /// the EPC stands in for the name when the line can't be found.
  static _Line _lineFor(
    DetachItem item,
    String cartEpc,
    List<CartItem> cart,
    VariantFields variantFields,
  ) {
    final wanted = cartEpc.toUpperCase();
    final product = cart
        .where((c) => c.epc?.toUpperCase() == wanted)
        .firstOrNull
        ?.item;
    final name = (product?.name ?? '').trim();
    return _Line(
      epc: item.epc,
      retries: item.retries,
      name: name.isEmpty ? item.epc : name,
      imgUrl: product?.imgUrl ?? '',
      colorHex: product?.colorSwatchHex(variantFields) ?? '',
      status: item.status,
    );
  }
}

class _Line {
  const _Line({
    required this.epc,
    required this.retries,
    required this.name,
    required this.imgUrl,
    required this.colorHex,
    required this.status,
  });

  final String epc;

  /// Failed tries so far: a new one means the item was just on the detacher.
  final int retries;
  final String name;
  final String imgUrl;
  final String colorHex;
  final DetachItemStatus status;
}

/// "Getting the detacher ready" — the reader is being handed over.
class _PreparingView extends StatelessWidget {
  const _PreparingView({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _DetacherAnimation(active: false),
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          title,
          textAlign: TextAlign.center,
          style: text.displaySmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Text(
          body,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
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

/// The detach step proper: animation, instructions, progress and the items.
class _DetachingView extends StatelessWidget {
  const _DetachingView({
    required this.state,
    required this.lines,
    required this.finishing,
    required this.onFinish,
  });

  final DetachState state;
  final List<_Line> lines;
  final bool finishing;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final total = lines.length;
    final released = state.releasedCount;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DetacherAnimation(active: !finishing),
        const SizedBox(height: KioskTokens.spaceM),
        Text(
          l10n.detachTitle,
          textAlign: TextAlign.center,
          style: text.displaySmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Text(
          l10n.detachBody,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        _ProgressCounter(
          released: released,
          total: total,
          semanticsLabel: l10n.detachProgress(released, total),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        _ItemList(lines: lines),
        const SizedBox(height: KioskTokens.spaceM),
        SizedBox(
          width: double.infinity,
          child: _FinishButton(
            // Every tag off: "I'm done" is the next step, so it stands out.
            prominent: total > 0 && released >= total,
            onPressed: finishing
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    onFinish();
                  },
            label: finishing ? l10n.detachFinishing : l10n.detachFinish,
          ),
        ),
      ],
    );
  }
}

/// "I'm done": quiet while tags are still on, the primary action once they
/// are all off.
class _FinishButton extends StatelessWidget {
  const _FinishButton({
    required this.prominent,
    required this.onPressed,
    required this.label,
  });

  final bool prominent;
  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: KioskTokens.spaceM),
    );
    final child = Text(label);
    return prominent
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : FilledButton.tonal(onPressed: onPressed, style: style, child: child);
  }
}

/// "1 / 4", centred: how many of the paid tags are off so far. The removed
/// count is the big number (and bumps as each tag releases); the total sits
/// smaller beside it. Screen readers get the full sentence.
class _ProgressCounter extends StatelessWidget {
  const _ProgressCounter({
    required this.released,
    required this.total,
    required this.semanticsLabel,
  });

  final int released;
  final int total;

  /// The full sentence ("1 of 4 tags removed") for screen readers.
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const figures = [FontFeature.tabularFigures()];
    final removedStyle = text.displayLarge?.copyWith(
      fontSize: 80,
      fontWeight: FontWeight.w800,
      height: 1,
      color: scheme.onSurface,
      fontFeatures: figures,
    );
    final totalStyle = text.headlineMedium?.copyWith(
      fontWeight: FontWeight.w700,
      height: 1,
      color: scheme.onSurfaceVariant,
      fontFeatures: figures,
    );
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      // Digits read left to right in every language.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            AnimatedSwitcher(
              duration: KioskTokens.motionMedium,
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: Tween(begin: 1.4, end: 1.0).animate(
                  CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
                ),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Text(
                '$released',
                key: ValueKey(released),
                style: removedStyle,
              ),
            ),
            Text(' / $total', style: totalStyle),
          ],
        ),
      ),
    );
  }
}

/// The paid hard-tagged items, as large cards.
///
/// Up to [maxFullRows] cards show in full. With more, the list stops partway
/// into the next card (a cut-off card reads as "scroll for more"), fades out
/// at the bottom, and shows a "N more items" pill that scrolls down when
/// tapped — all until the end of the list is reached. The scrollbar shows only
/// while the list is moving.
class _ItemList extends StatefulWidget {
  const _ItemList({required this.lines});

  final List<_Line> lines;

  /// Height of one item card plus the gap below it. Large, so the shopper can
  /// match the picture to the item in their hand.
  static const double rowHeight = 128;

  /// Cards shown in full before the list scrolls.
  static const int maxFullRows = 3;

  /// How much of the next card peeks out when the list scrolls.
  static const double peek = 0.6;

  @override
  State<_ItemList> createState() => _ItemListState();
}

class _ItemListState extends State<_ItemList> {
  final _scroll = ScrollController();

  /// Cards not (fully) visible below the viewport.
  int _hiddenBelow = 0;

  int get _count => widget.lines.length;

  bool get _scrolls => _count > _ItemList.maxFullRows;

  double get _viewportHeight => _scrolls
      ? (_ItemList.maxFullRows - 1 + _ItemList.peek) * _ItemList.rowHeight
      : _count * _ItemList.rowHeight;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateHidden);
    _hiddenBelow = _hiddenBelowAt(0);
  }

  /// Per item, how many times it has been in focus; bumping it replays the
  /// card's highlight.
  final Map<String, int> _focus = {};

  /// True while the list moves itself to the item just detached; the
  /// scrollbar stays hidden then (it's for the shopper's own scrolling).
  bool _autoScrolling = false;

  @override
  void didUpdateWidget(_ItemList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lines.length != _count) _updateHidden();
    final current = _justDetached(oldWidget.lines);
    if (current != null) {
      _focus.update(widget.lines[current].epc, (n) => n + 1, ifAbsent: () => 1);
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(current));
    }
  }

  /// The item that was just on the detacher — the last one whose tag released
  /// or failed since [before] — or null.
  int? _justDetached(List<_Line> before) {
    final was = {for (final l in before) l.epc: l};
    int? found;
    for (var i = 0; i < _count; i++) {
      final line = widget.lines[i];
      final old = was[line.epc];
      if (old == null) continue;
      if (old.status != line.status || old.retries != line.retries) found = i;
    }
    return found;
  }

  /// Scroll card [index] into the middle of the list if it isn't fully shown.
  void _reveal(int index) {
    if (!mounted || !_scroll.hasClients) return;
    const row = _ItemList.rowHeight;
    const card = row - KioskTokens.spaceS;
    final position = _scroll.position;
    final top = index * row;
    final shown =
        top >= position.pixels &&
        top + card <= position.pixels + position.viewportDimension;
    if (shown) return;
    _autoScrolling = true;
    _scroll
        .animateTo(
          (top - (position.viewportDimension - card) / 2).clamp(
            0.0,
            position.maxScrollExtent,
          ),
          duration: KioskTokens.motionMedium,
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _autoScrolling = false);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int _hiddenBelowAt(double offset) {
    // A card counts as seen once its picture and name are on screen (its gap
    // and lower edge may still be cut off).
    const seenFraction = 0.8;
    final seen =
        ((offset + _viewportHeight) / _ItemList.rowHeight + 1 - seenFraction)
            .floor();
    return math.max(0, _count - seen);
  }

  void _updateHidden() {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    final hidden = _hiddenBelowAt(offset);
    if (hidden != _hiddenBelow) setState(() => _hiddenBelow = hidden);
  }

  void _scrollDown() {
    if (!_scroll.hasClients) return;
    HapticFeedback.selectionClick();
    final position = _scroll.position;
    _scroll.animateTo(
      math.min(
        position.maxScrollExtent,
        position.pixels + (_ItemList.maxFullRows - 1) * _ItemList.rowHeight,
      ),
      duration: KioskTokens.motionMedium,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final moreBelow = _scrolls && _hiddenBelow > 0;

    Widget list = ListView.builder(
      controller: _scroll,
      itemCount: _count,
      itemExtent: _ItemList.rowHeight,
      // Side room so the cards' shadow isn't cut off.
      padding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceXS),
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.only(bottom: KioskTokens.spaceS),
        child: _LineCard(
          line: widget.lines[i],
          focus: _focus[widget.lines[i].epc] ?? 0,
        ),
      ),
    );
    if (_scrolls) {
      list = Scrollbar(
        controller: _scroll,
        // Only while scrolling: at rest the cut-off card and the pill already
        // say there's more.
        thumbVisibility: false,
        notificationPredicate: (notification) =>
            !_autoScrolling && defaultScrollNotificationPredicate(notification),
        thickness: 6,
        radius: const Radius.circular(3),
        child: ShaderMask(
          // Fade the bottom edge out while more cards wait below.
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black,
              Colors.black,
              moreBelow ? Colors.transparent : Colors.black,
            ],
            stops: const [0, 0.84, 1],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: list,
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: _viewportHeight,
      child: Stack(
        children: [
          Positioned.fill(child: list),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: KioskTokens.spaceS,
            child: Center(
              child: AnimatedSwitcher(
                duration: KioskTokens.motionMedium,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: animation, child: child),
                ),
                child: moreBelow
                    ? _MorePill(
                        key: ValueKey(_hiddenBelow),
                        label: l10n.detachMoreItems(_hiddenBelow),
                        scheme: scheme,
                        onTap: _scrollDown,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "3 more items ↓" — sits over the bottom of the list while cards are hidden
/// below; tapping scrolls down.
class _MorePill extends StatelessWidget {
  const _MorePill({
    super.key,
    required this.label,
    required this.scheme,
    required this.onTap,
  });

  final String label;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: scheme.primary,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              KioskTokens.spaceM,
              KioskTokens.spaceXS,
              KioskTokens.spaceS,
              KioskTokens.spaceXS,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: text.labelLarge?.copyWith(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: KioskTokens.spaceXS),
                Icon(
                  Icons.keyboard_double_arrow_down_rounded,
                  size: 20,
                  color: scheme.onPrimary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One paid item: picture, name and where its tag stands — styled like the
/// cart's product cards. Once its tag is off the card turns green. Each time [focus] goes up — the item
/// was just on the detacher — the card flashes to draw the eye.
class _LineCard extends StatelessWidget {
  const _LineCard({required this.line, required this.focus});

  final _Line line;
  final int focus;

  static const _green = Color(0xFF1F9D55);
  static const _flash = Duration(milliseconds: 1600);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final released = line.status.isReleased;
    final base = released ? _green.withValues(alpha: 0.18) : scheme.surface;
    final accent = released
        ? _green.withValues(alpha: 0.45)
        : scheme.error.withValues(alpha: 0.18);

    return DecoratedBox(
      // Same card as the cart's product list: no border, a soft lift.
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
      child: TweenAnimationBuilder<double>(
        // A new focus count restarts the flash; none yet means no flash.
        key: ValueKey(focus),
        tween: Tween(begin: focus == 0 ? 0 : 1, end: 0),
        duration: _flash,
        curve: Curves.easeInCubic,
        builder: (context, flash, child) => Material(
          color: Color.alphaBlend(
            accent.withValues(alpha: accent.a * flash),
            base,
          ),
          borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The picture fills the card's leading edge, as in the cart.
            _Thumb(line: line),
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: KioskTokens.spaceM,
                  end: KioskTokens.spaceS,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: KioskTokens.spaceS),
                    _StatusChip(status: line.status),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where an item's tag stands: a large icon with its label underneath, at the
/// far end of the card from the picture.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final DetachItemStatus status;

  /// Fixed, so names line up whatever the status label's length.
  static const double _width = 104;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    const green = Color(0xFF1F9D55);
    final (IconData icon, String label, Color color) = switch (status) {
      DetachItemStatus.detached || DetachItemStatus.detachedUnmarked => (
        Icons.check_circle_rounded,
        l10n.detachItemReleased,
        green,
      ),
      DetachItemStatus.failed => (
        Icons.replay_rounded,
        l10n.detachItemRetry,
        scheme.error,
      ),
      DetachItemStatus.waiting || DetachItemStatus.notDetachable => (
        Icons.hourglass_top_rounded,
        l10n.detachItemWaiting,
        scheme.onSurfaceVariant,
      ),
    };
    return SizedBox(
      width: _width,
      child: AnimatedSwitcher(
        duration: KioskTokens.motionFast,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        // Shrinks, rather than overflows, if a two-line label won't fit the
        // card's height.
        child: FittedBox(
          key: ValueKey(status),
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: _width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 56, color: color),
                const SizedBox(height: KioskTokens.spaceXS),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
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

/// Product image, or its color swatch when there is none.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.line});

  final _Line line;

  static const double _width = 120;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hex = line.colorHex.replaceFirst('#', '');
    final parsed = hex.length == 6 ? int.tryParse('FF$hex', radix: 16) : null;
    return Container(
      width: _width,
      color: parsed != null ? Color(parsed) : scheme.tertiary,
      child: line.imgUrl.isNotEmpty
          ? Image.network(
              line.imgUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : const SizedBox.shrink(),
            )
          : null,
    );
  }
}

/// The detacher could not be armed or stopped answering.
class _FailedView extends StatelessWidget {
  const _FailedView({
    required this.title,
    required this.body,
    required this.retryLabel,
    required this.skipLabel,
    required this.onRetry,
    required this.onSkip,
  });

  final String title;
  final String body;
  final String retryLabel;
  final String skipLabel;
  final VoidCallback onRetry;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 136,
          height: 136,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.errorContainer,
          ),
          child: Icon(
            Icons.link_off_rounded,
            size: 76,
            color: scheme.onErrorContainer,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          title,
          textAlign: TextAlign.center,
          style: text.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: scheme.error,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Text(
          body,
          textAlign: TextAlign.center,
          style: text.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onSkip,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    vertical: KioskTokens.spaceM,
                  ),
                ),
                child: ButtonLabel(skipLabel),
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
                child: ButtonLabel(retryLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A looping illustration of a real hard-tag detach, side view: a garment held
/// by a dome hard tag lowers onto the counter detacher until the tag nests in
/// its cup, the magnetic field pulses (status LED amber), then the pin and the
/// fabric lift free while the tag stays in the cup (LED green, check) — and
/// the loop restarts. [active] false shows the detacher alone with a breathing
/// LED, while it is being prepared.
class _DetacherAnimation extends StatefulWidget {
  const _DetacherAnimation({required this.active});

  final bool active;

  @override
  State<_DetacherAnimation> createState() => _DetacherAnimationState();
}

class _DetacherAnimationState extends State<_DetacherAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  )..repeat();

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: _DetacherPainter.size.width,
      height: _DetacherPainter.size.height,
      child: CustomPaint(
        painter: _DetacherPainter(
          progress: _loop,
          active: widget.active,
          field: scheme.primary,
          counter: scheme.outlineVariant,
        ),
      ),
    );
  }
}

class _DetacherPainter extends CustomPainter {
  _DetacherPainter({
    required this.progress,
    required this.active,
    required this.field,
    required this.counter,
  }) : super(repaint: progress);

  static const size = Size(240, 190);

  final Animation<double> progress;
  final bool active;

  /// Magnetic-field pulse colour.
  final Color field;

  /// Counter-top line colour.
  final Color counter;

  static const _cx = 120.0;

  // Device geometry: the housing's top face sits at [_deckY].
  static const _deckY = 132.0;
  static const _baseY = 180.0;

  // Tag geometry at rest (dome nested in the cup).
  static const _tagTop = 113.0;
  static const _tagRim = 120.0;
  static const _tagBottom = 143.0;

  /// The recessed cup on the deck.
  static final _cup = Rect.fromCenter(
    center: const Offset(_cx, _deckY + 1),
    width: 78,
    height: 15,
  );

  static const _green = Color(0xFF1F9D55);
  static const _amber = Color(0xFFF5A524);

  /// 0→1 across [begin, end] of the loop, eased.
  static double _seg(double t, double begin, double end) => Curves
      .easeInOutCubic
      .transform(((t - begin) / (end - begin)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size _) {
    final t = progress.value;
    // Timeline: lower 0–.28, field .28–.56, release .56–.72, check .62–.74,
    // fade out .84–1.
    final lower = active ? _seg(t, 0, 0.28) : 0.0;
    final pulse = active ? _seg(t, 0.28, 0.56) : 0.0;
    final release = active ? _seg(t, 0.56, 0.72) : 0.0;
    final check = active ? ((t - 0.62) / 0.12).clamp(0.0, 1.0) : 0.0;
    final fade = active ? 1 - _seg(t, 0.84, 1) : 0.0;
    final breathe = 0.5 + 0.5 * math.sin(t * 4 * math.pi);

    final led = !active
        ? Color.lerp(const Color(0xFF5B6268), field, 0.35 + 0.5 * breathe)!
        : release > 0.05
        ? _green
        : pulse > 0
        ? _amber
        : const Color(0xFF5B6268);

    _paintCounter(canvas);
    _paintHousing(canvas, led);
    if (pulse > 0 && pulse < 1) _paintField(canvas, pulse);
    if (fade > 0) {
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Colors.black.withValues(alpha: fade),
      );
      final drop = -78 * (1 - lower);
      final lift = -40 * release;
      _paintPinShaft(canvas, drop + lift);
      _paintTag(canvas, drop);
      _paintFabric(canvas, drop + lift);
      _paintPinHead(canvas, drop + lift);
      if (check > 0) {
        _paintCheck(
          canvas,
          Offset(_cx + 52, _tagTop - 36 + drop + lift),
          Curves.elasticOut.transform(check),
        );
      }
      canvas.restore();
    }
  }

  void _paintCounter(Canvas canvas) {
    canvas.drawLine(
      const Offset(8, _baseY + 1),
      const Offset(232, _baseY + 1),
      Paint()
        ..color = counter
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The counter-top detacher: a low dark housing, its lighter top deck with
  /// the recessed cup, and a status LED on the front.
  void _paintHousing(Canvas canvas, Color led) {
    // Soft shadow on the counter.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(_cx, _baseY),
        width: 176,
        height: 10,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    // Front body.
    final body = RRect.fromLTRBAndCorners(
      38,
      _deckY,
      202,
      _baseY,
      bottomLeft: const Radius.circular(14),
      bottomRight: const Radius.circular(14),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3A4045), Color(0xFF23272A)],
        ).createShader(body.outerRect),
    );
    // Top deck (seen slightly from above).
    final deck = Rect.fromCenter(
      center: const Offset(_cx, _deckY),
      width: 164,
      height: 28,
    );
    canvas.drawOval(
      deck,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6B737A), Color(0xFF4A5157)],
        ).createShader(deck),
    );
    // Recessed cup the tag's dome nests in.
    final cup = _cup;
    canvas.drawOval(
      cup,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, 0.4),
          colors: [Color(0xFF15181A), Color(0xFF30363A)],
        ).createShader(cup),
    );
    canvas.drawOval(
      cup,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF7D868D),
    );
    // Status LED, with a glow.
    final ledRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(_cx, 160), width: 22, height: 5),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      ledRect.inflate(3),
      Paint()
        ..color = led.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(ledRect, Paint()..color = led);
  }

  /// Magnetic field rings spreading from the cup.
  void _paintField(Canvas canvas, double pulse) {
    for (final delay in const [0.0, 0.4]) {
      if (pulse <= delay) continue;
      final p = (pulse - delay) / (1 - delay);
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(_cx, _deckY - 4),
          width: 90 + 110 * p,
          height: 22 + 50 * p,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = field.withValues(alpha: 0.55 * (1 - p)),
      );
    }
  }

  /// The pin's shaft; the tag and fabric drawn over it hide the parts inside.
  void _paintPinShaft(Canvas canvas, double dy) {
    canvas.drawLine(
      Offset(_cx, _tagTop - 16 + dy),
      Offset(_cx, _tagTop + 18 + dy),
      Paint()
        ..color = const Color(0xFF9AA2A8)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }

  /// A dome hard tag: a flat rim against the fabric, the dome facing down.
  void _paintTag(Canvas canvas, double dy) {
    // Once down, the dome sinks into the cup: hide what is below its lip.
    canvas.save();
    canvas.clipPath(
      Path()
        ..addRect(Rect.fromLTRB(0, 0, size.width, _cup.center.dy))
        ..addOval(_cup),
    );
    final dome = Path()
      ..moveTo(_cx - 34, _tagRim + dy)
      ..cubicTo(
        _cx - 30,
        _tagBottom + 2 + dy,
        _cx + 30,
        _tagBottom + 2 + dy,
        _cx + 34,
        _tagRim + dy,
      )
      ..close();
    final bounds = Rect.fromLTRB(
      _cx - 36,
      _tagTop + dy,
      _cx + 36,
      _tagBottom + dy,
    );
    canvas.drawPath(
      dome,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF1F3F4), Color(0xFFB9BFC4)],
        ).createShader(bounds),
    );
    final rim = RRect.fromLTRBR(
      _cx - 38,
      _tagTop + dy,
      _cx + 38,
      _tagRim + 1 + dy,
      const Radius.circular(4),
    );
    canvas.drawRRect(
      rim,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE4E7E9), Color(0xFFC4CACE)],
        ).createShader(rim.outerRect),
    );
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF8E969C);
    canvas.drawPath(dome, outline);
    canvas.drawRRect(rim, outline);
    canvas.restore();
  }

  /// The garment: a soft fold of denim with a stitched hem.
  void _paintFabric(Canvas canvas, double dy) {
    const top = _tagTop - 12;
    const bottom = _tagTop;
    final cloth = Path()
      ..moveTo(_cx - 78, top + 3 + dy)
      ..quadraticBezierTo(_cx - 40, top - 3 + dy, _cx, top + dy)
      ..quadraticBezierTo(_cx + 40, top + 3 + dy, _cx + 78, top - 1 + dy)
      ..lineTo(_cx + 74, bottom + dy)
      ..quadraticBezierTo(_cx, bottom + 2 + dy, _cx - 74, bottom + dy)
      ..close();
    canvas.drawPath(
      cloth,
      Paint()
        ..shader =
            const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF5E86BD), Color(0xFF3F6496)],
            ).createShader(
              Rect.fromLTRB(_cx - 78, top + dy, _cx + 78, bottom + dy),
            ),
    );
    // Stitching.
    final stitch = Paint()
      ..color = const Color(0xFFE8B04B)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var x = _cx - 68; x < _cx + 66; x += 9) {
      canvas.drawLine(
        Offset(x, bottom - 3.5 + dy),
        Offset(x + 4.5, bottom - 3.5 + dy),
        stitch,
      );
    }
  }

  /// The tack head of the pin, on top of the fabric.
  void _paintPinHead(Canvas canvas, double dy) {
    final head = RRect.fromLTRBR(
      _cx - 13,
      _tagTop - 22 + dy,
      _cx + 13,
      _tagTop - 12 + dy,
      const Radius.circular(5),
    );
    canvas.drawRRect(
      head,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFDCE0E3), Color(0xFF8A9298)],
        ).createShader(head.outerRect),
    );
    canvas.drawRRect(
      head,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF6E767C),
    );
  }

  /// The green "released" check badge.
  void _paintCheck(Canvas canvas, Offset center, double scale) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    canvas.drawCircle(
      Offset.zero,
      19,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(Offset.zero, 18, Paint()..color = _green);
    canvas.drawPath(
      Path()
        ..moveTo(-8, 0)
        ..lineTo(-2.5, 6)
        ..lineTo(8.5, -6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DetacherPainter old) =>
      old.active != active || old.field != field || old.counter != counter;
}
