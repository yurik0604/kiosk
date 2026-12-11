import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/locale/locale_controller.dart';
import '../../core/network/connectivity_controller.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/balanced_text.dart';
import '../../core/widgets/idle_timeout_detector.dart';
import '../../core/widgets/out_of_service_dialog.dart';
import '../../l10n/generated/app_localizations.dart';
import '../catalog/data/catalog_sync_controller.dart';
import '../catalog/domain/catalog_state.dart';
import '../catalog/presentation/catalog_update_wait_dialog.dart';
import '../checkout/data/payment_terminal_status_provider.dart';
import '../kiosk/data/kiosk_controller.dart';
import '../kiosk/domain/kiosk_preferences.dart';
import '../printer/data/printer_controller.dart';
import '../rfid/data/rfid_reader_controller.dart';
import '../rfid/domain/reader_status.dart';
import '../session/data/session_controller.dart';
import 'data/home_photos_controller.dart';

Future<void> _startSession(BuildContext context, WidgetRef ref) async {
  // Gate the session on a ready reader: if it isn't connected (offline,
  // errored, disconnected, or still connecting) the kiosk can't scan, so tell
  // the shopper it's out of service and don't enter a dead session. A
  // barcode-only kiosk has no reader to wait for.
  final readerReady =
      !ref.read(kioskScanModeProvider).usesRfidReader ||
      ref.read(rfidReaderControllerProvider).status.isConnected;
  if (!readerReady) {
    await showOutOfServiceDialog(context);
    return;
  }
  // Nor when the shopper couldn't pay: no usable card terminal (off, not
  // paired, not supported) or one that stopped answering. Better turned away
  // here than at the checkout with a full cart.
  if (!ref.read(canTakePaymentProvider)) {
    await showOutOfServiceDialog(context);
    return;
  }
  // A catalog update empties the catalog while it imports: let it finish
  // before the shopper starts.
  await waitForCatalogUpdate(context, ref);
  if (!context.mounted) return;
  // A clean cart for the new shopper. Membership is offered in the cart
  // itself, once items are in, so the visit starts straight at the cart.
  ref.read(sessionControllerProvider.notifier).reset();
  context.go(AppRoutes.session);
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    void start() => _startSession(context, ref);
    final locales = ref.read(localeControllerProvider.notifier);
    final languageChanged =
        ref.watch(localeControllerProvider) != locales.defaultLocale;

    return PopScope(
      canPop: false,
      // A shopper switched the language, then walked away without starting:
      // after a minute untouched, back to the kiosk's language for the next.
      child: IdleTimeoutDetector(
        enabled: languageChanged,
        timeout: const Duration(minutes: 1),
        onTimeout: locales.resetToDefault,
        child: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(KioskTokens.spaceL),
              child: Column(
                children: [
                  _TopBar(onOpenMenu: () => context.push(AppRoutes.menu)),
                  const SizedBox(height: KioskTokens.spaceL),
                  const Expanded(child: _AttractPanel()),
                  const SizedBox(height: KioskTokens.spaceL),
                  _StartButton(label: l10n.clickToStart, onTap: start),
                  const SizedBox(height: KioskTokens.spaceL),
                  const _LanguageSwitcher(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.onOpenMenu});

  /// Opens the staff menu: a tap on the header's store icon (the row has no
  /// separate menu button).
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final readerStatus = ref.watch(
      rfidReaderControllerProvider.select((s) => s.status),
    );
    // A barcode-only kiosk runs no reader: its (offline) status isn't a fault.
    final usesReader = ref.watch(kioskScanModeProvider).usesRfidReader;
    final printerState = ref.watch(printerControllerProvider);
    final internetStatus = ref.watch(
      connectivityControllerProvider.select((s) => s.status),
    );
    final catalog = ref.watch(catalogSyncControllerProvider);
    final terminal =
        ref.watch(paymentTerminalStatusProvider).value ??
        PaymentTerminalStatus.loading;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // The store icon opens the staff menu. A bare icon (no tile), with a
        // circular ink ripple on tap.
        Tooltip(
          message: l10n.menu,
          child: Semantics(
            button: true,
            label: l10n.menu,
            child: InkResponse(
              onTap: onOpenMenu,
              radius: 28,
              child: SizedBox(
                width: 56,
                height: 56,
                child: Icon(
                  KioskTokens.brandIcon,
                  // The theme's text color, like the title beside it.
                  color: Theme.of(context).colorScheme.onSurface,
                  size: 32,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Expanded(
          child: Text(
            l10n.topBarSubtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontSize: 26),
          ),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Staff-only health indicators (internet / catalog / reader /
            // printer / payment terminal), folded into one summary dot so
            // they don't compete with customer-facing content; a tap opens
            // the icons, where color carries each state and the tooltip
            // (long-press) the detail.
            _StatusSummary(
              items: [
                _StatusGlyph(
                  icon: internetStatus.isOnline
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  health: _internetHealth(internetStatus),
                  tooltip: internetStatus.isOnline ? l10n.online : l10n.offline,
                ),
                // ALWAYS shown: gray until a group/catalog is initialized.
                _StatusGlyph(
                  icon: _catalogIcon(catalog),
                  health: _catalogHealth(catalog),
                  tooltip: _catalogTooltip(catalog, l10n),
                  spinning: _catalogBusy(catalog),
                ),
                if (usesReader)
                  _StatusGlyph(
                    icon: Icons.sensors_rounded,
                    health: _readerHealth(readerStatus),
                    tooltip: readerStatus.isConnected
                        ? l10n.online
                        : l10n.offline,
                  ),
                // Reflects lifecycle + last hardware snapshot (paper / cover /
                // error), so a jam or empty roll shows red here too.
                _StatusGlyph(
                  icon: Icons.print_rounded,
                  health: _printerHealth(printerState),
                  tooltip: _printerTooltip(printerState, l10n),
                ),
                // Payment setup + whether the terminal answers (re-checked
                // while home is shown), so an unpaired or switched-off
                // terminal shows before a shopper reaches the checkout.
                _StatusGlyph(
                  icon: _terminalIcon(terminal),
                  health: _terminalHealth(terminal),
                  tooltip: _terminalTooltip(terminal, l10n),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  _Health _readerHealth(ReaderStatus s) => switch (s) {
    ReaderStatus.reading ||
    ReaderStatus.connected ||
    ReaderStatus.idle => _Health.ok,
    ReaderStatus.connecting => _Health.busy,
    // Not connected is a real problem for a kiosk that can't scan, so flag it
    // red rather than a passive gray.
    ReaderStatus.error ||
    ReaderStatus.offline ||
    ReaderStatus.disconnected => _Health.fault,
  };

  IconData _terminalIcon(PaymentTerminalStatus s) => switch (s) {
    PaymentTerminalStatus.loading ||
    PaymentTerminalStatus.checking ||
    PaymentTerminalStatus.online => Icons.credit_card_rounded,
    PaymentTerminalStatus.off ||
    PaymentTerminalStatus.notSetUp ||
    PaymentTerminalStatus.unsupported ||
    PaymentTerminalStatus.offline => Icons.credit_card_off_rounded,
  };

  _Health _terminalHealth(PaymentTerminalStatus s) => switch (s) {
    PaymentTerminalStatus.online => _Health.ok,
    PaymentTerminalStatus.checking => _Health.busy,
    // Not loaded yet, or card payment deliberately off (gray).
    PaymentTerminalStatus.loading || PaymentTerminalStatus.off => _Health.idle,
    PaymentTerminalStatus.notSetUp ||
    PaymentTerminalStatus.unsupported ||
    PaymentTerminalStatus.offline => _Health.fault,
  };

  String _terminalTooltip(PaymentTerminalStatus s, AppLocalizations l10n) =>
      switch (s) {
        PaymentTerminalStatus.loading => l10n.terminalStatusLoading,
        PaymentTerminalStatus.off => l10n.terminalStatusOff,
        PaymentTerminalStatus.notSetUp => l10n.terminalStatusNotSetUp,
        PaymentTerminalStatus.unsupported => l10n.terminalStatusUnsupported,
        PaymentTerminalStatus.checking => l10n.terminalStatusChecking,
        PaymentTerminalStatus.online => l10n.terminalStatusOnline,
        PaymentTerminalStatus.offline => l10n.terminalStatusOffline,
      };

  _Health _internetHealth(ConnectivityStatus s) => switch (s) {
    ConnectivityStatus.online => _Health.ok,
    ConnectivityStatus.offline => _Health.fault,
    ConnectivityStatus.unknown => _Health.idle,
  };

  /// True when the last hardware snapshot reports a blocking condition (out of
  /// paper, cover open, offline, mechanical error). A healthy or never-queried
  /// snapshot doesn't trip this.
  bool _printerHardwareBlocked(PrinterState s) =>
      s.hardware?.blocksPrinting ?? false;

  _Health _printerHealth(PrinterState s) {
    // Hardware trouble (jam / empty roll / open cover) overrides an otherwise
    // "ready" lifecycle status.
    if (_printerHardwareBlocked(s)) return _Health.fault;
    return switch (s.status) {
      PrinterStatus.ready => _Health.ok,
      PrinterStatus.printing => _Health.busy,
      PrinterStatus.error => _Health.fault,
      PrinterStatus.unconfigured => _Health.idle, // no printer set up yet
    };
  }

  String _printerTooltip(PrinterState s, AppLocalizations l10n) {
    if (_printerHardwareBlocked(s)) {
      // Prefer the specific hardware reason (e.g. "Out of paper") when known.
      return s.hardware?.blockReason ?? l10n.printerStatusAttention;
    }
    switch (s.status) {
      case PrinterStatus.ready:
        return l10n.printerStatusReady;
      case PrinterStatus.printing:
        return l10n.printerStatusPrinting;
      case PrinterStatus.error:
        return s.lastError ?? l10n.printerStatusError;
      case PrinterStatus.unconfigured:
        return l10n.printerStatusUnconfigured;
    }
  }

  /// True when a group is selected but the catalog has never synced locally —
  /// no local sync date and nothing imported, and no sync/check in flight.
  /// This is the "catalog doesn't exist yet" state, flagged red.
  bool _catalogNeverSynced(CatalogState c) =>
      c.currentGroupId != null &&
      !c.isSyncing &&
      !c.isCheckingForUpdates &&
      c.localSyncDate == null &&
      c.totalItems == 0;

  /// True before any catalog status exists — no group has been resolved yet
  /// (the window between login and group init). The icon renders gray here.
  bool _catalogUninitialized(CatalogState c) => c.currentGroupId == null;

  /// A check or download is running.
  bool _catalogBusy(CatalogState c) => c.isSyncing || c.isCheckingForUpdates;

  // The product-catalog glyph (matches the menu's "Catalog" entry), swapped
  // for a spinning sync glyph while a check or download runs; the other
  // states are conveyed by color + tooltip.
  IconData _catalogIcon(CatalogState c) =>
      _catalogBusy(c) ? Icons.autorenew_rounded : Icons.category_rounded;

  _Health _catalogHealth(CatalogState c) {
    if (_catalogUninitialized(c)) return _Health.idle; // no status yet
    if (_catalogBusy(c)) return _Health.busy;
    if (c.hasError || _catalogNeverSynced(c)) {
      return _Health.fault; // failed / not synced yet
    }
    if (c.needsSync) return _Health.notice; // update available
    return _Health.ok; // ready
  }

  String _catalogTooltip(CatalogState c, AppLocalizations l10n) {
    if (_catalogUninitialized(c)) return l10n.catalogStatusInitializing;
    if (_catalogBusy(c)) return l10n.catalogStatusSyncing;
    if (c.hasError) return l10n.catalogStatusFailed;
    if (_catalogNeverSynced(c)) return l10n.catalogPressSyncToStart;
    if (c.needsSync) return l10n.catalogStatusUpdateAvailable;
    return l10n.catalogStatusUpToDate;
  }
}

/// How one device or service is doing, as the top bar shows it. Declared from
/// the least to the most urgent: the summary dot takes the most urgent.
enum _Health {
  /// No status yet, or deliberately off (card payment disabled): gray.
  idle,

  /// Working: green.
  ok,

  /// Fine, with something waiting (a catalog update): the warm tertiary.
  notice,

  /// Working on it (connecting, syncing, printing): the gold secondary.
  busy,

  /// A problem staff should look at: red.
  fault;

  Color color(ColorScheme scheme) => switch (this) {
    _Health.idle => scheme.outline,
    _Health.ok => KioskTokens.statusOnline,
    _Health.notice => scheme.tertiary,
    _Health.busy => scheme.secondary,
    _Health.fault => KioskTokens.statusOffline,
  };
}

/// The staff-only status indicators folded into one dot, colored for the most
/// urgent of them (red when anything is wrong, gold while something is busy,
/// green when all is well). The icons themselves are for staff: they open
/// out to its side, one after another, as a quiet pill only after
/// [_unlockTaps] taps within [_unlockWindow] — a shopper's stray tap does
/// nothing. One tap, or [_openFor] untouched, folds them back.
class _StatusSummary extends StatefulWidget {
  const _StatusSummary({required this.items});

  final List<_StatusGlyph> items;

  @override
  State<_StatusSummary> createState() => _StatusSummaryState();
}

class _StatusSummaryState extends State<_StatusSummary>
    with SingleTickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 360);
  static const Duration _openFor = Duration(seconds: 10);
  static const int _unlockTaps = 5;
  static const Duration _unlockWindow = Duration(seconds: 5);
  static const double _gap = 6;
  static const double _dot = 14;

  /// How much of the reveal each icon's own fade-in takes; the rest staggers
  /// their starts, so they come out one after another.
  static const double _itemShare = 0.5;

  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: _duration,
  );
  late final Animation<double> _width = CurvedAnimation(
    parent: _reveal,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  Timer? _autoClose;

  /// When the recent taps on the closed dot came, oldest first.
  final List<DateTime> _taps = [];

  bool get _open => _reveal.isForwardOrCompleted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: the icons appear and go at once.
    _reveal.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _duration;
  }

  @override
  void dispose() {
    _autoClose?.cancel();
    _reveal.dispose();
    super.dispose();
  }

  void _onTap() {
    if (_open) {
      _autoClose?.cancel();
      _reveal.reverse();
      setState(() {}); // announces the closed state to a screen reader
      return;
    }
    final now = DateTime.now();
    _taps
      ..removeWhere((t) => now.difference(t) > _unlockWindow)
      ..add(now);
    if (_taps.length < _unlockTaps) return;
    _taps.clear();
    _reveal.forward();
    _autoClose = Timer(_openFor, () {
      if (mounted) _reveal.reverse();
    });
    setState(() {}); // announces the open state to a screen reader
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final items = widget.items;
    final summary = items
        .map((i) => i.health)
        .fold(_Health.idle, (a, b) => a.index >= b.index ? a : b)
        .color(scheme);
    final stagger = items.length > 1
        ? (1 - _itemShare) / (items.length - 1)
        : 0.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Grows out of the dot's side (its start edge, whichever side that is
        // in the current language).
        SizeTransition(
          sizeFactor: _width,
          axis: Axis.horizontal,
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: _gap),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: _gap,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      _RevealItem(
                        animation: CurvedAnimation(
                          parent: _reveal,
                          curve: Interval(
                            i * stagger,
                            i * stagger + _itemShare,
                            curve: Curves.easeOutBack,
                          ),
                          reverseCurve: Interval(
                            i * stagger,
                            i * stagger + _itemShare,
                            curve: Curves.easeIn,
                          ),
                        ),
                        child: items[i],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Semantics(
          expanded: _open,
          label: l10n.deviceStatus,
          // No ripple: nothing hints a shopper that the dot does anything.
          child: GestureDetector(
            onTap: _onTap,
            behavior: HitTestBehavior.opaque,
            child: SizedBox.square(
              dimension: KioskTokens.touchTargetSmall,
              child: Center(
                // The dot in a soft halo of its own color.
                child: AnimatedContainer(
                  duration: KioskTokens.motionMedium,
                  width: _dot + 8,
                  height: _dot + 8,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: summary.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: AnimatedContainer(
                    duration: KioskTokens.motionMedium,
                    width: _dot,
                    height: _dot,
                    decoration: BoxDecoration(
                      color: summary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One status icon coming out of the summary: it fades in and grows from
/// slightly small as [animation] runs.
class _RevealItem extends StatelessWidget {
  const _RevealItem({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: animation.drive(Tween(begin: 0.0, end: 1.0)),
    child: ScaleTransition(
      scale: animation.drive(Tween(begin: 0.6, end: 1.0)),
      child: child,
    ),
  );
}

/// A single small, color-coded status icon with a tooltip for staff.
class _StatusGlyph extends StatelessWidget {
  const _StatusGlyph({
    required this.icon,
    required this.health,
    required this.tooltip,
    this.spinning = false,
  });

  final IconData icon;
  final _Health health;
  final String tooltip;

  /// Rotates the icon clockwise, for work in progress.
  final bool spinning;

  static const double _size = 16;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(
      icon,
      size: _size,
      color: health.color(Theme.of(context).colorScheme),
    );
    return Tooltip(
      message: tooltip,
      child: spinning ? _Spinning(child: glyph) : glyph,
    );
  }
}

/// Turns [child] clockwise, once a second, while it is shown. Holds still
/// when the system asks for reduced motion.
class _Spinning extends StatefulWidget {
  const _Spinning({required this.child});

  final Widget child;

  @override
  State<_Spinning> createState() => _SpinningState();
}

class _SpinningState extends State<_Spinning>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turns = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turns.stop();
    } else if (!_turns.isAnimating) {
      _turns.repeat();
    }
  }

  @override
  void dispose() {
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RotationTransition(turns: _turns, child: widget.child);
}

/// The home screen's main area: the store's photos, full-bleed and fading
/// slowly from one to the next, with the welcome message over them. With no
/// photo to show (none set, or none loads — e.g. offline) it is a calm panel
/// with the store's icon and name instead. A tap on a photo shows the next
/// one; only the START button under it starts a visit.
class _AttractPanel extends ConsumerWidget {
  const _AttractPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final usesReader = ref.watch(kioskScanModeProvider).usesRfidReader;
    final title = l10n.homeWelcome;
    final hint = usesReader ? l10n.homeHintRfid : l10n.homeHintBarcode;
    final radius = BorderRadius.circular(KioskTokens.radiusLarge);

    return Semantics(
      label: '$title. $hint',
      excludeSemantics: true,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: _Slideshow(
          slides: ref.watch(homePhotosProvider),
          fallback: _StorePanel(title: title, hint: hint),
          overlay: _WelcomeMessage(title: title, hint: hint, onPhoto: true),
        ),
      ),
    );
  }
}

/// Cycles through [slides] (photos stored on the device), each shown for
/// [_slideDuration] with a slow zoom and a cross-fade to the next, [overlay] on
/// top. Each photo is decoded once, at most the screen's size, before it takes
/// part — so a photo that can't be decoded never shows as a blank frame; until
/// one is ready, [fallback] shows. A tap shows the next photo at once, and the
/// next change waits a full [_slideDuration] from then.
class _Slideshow extends StatefulWidget {
  const _Slideshow({
    required this.slides,
    required this.fallback,
    required this.overlay,
  });

  final List<File> slides;
  final Widget fallback;
  final Widget overlay;

  @override
  State<_Slideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<_Slideshow> {
  static const Duration _slideDuration = Duration(seconds: 8);
  static const Duration _fadeDuration = Duration(milliseconds: 600);

  /// How far a photo zooms in over its time on screen.
  static const double _zoom = 0.06;

  final Set<String> _ready = {};
  final Set<String> _loading = {};
  Timer? _advance;
  int _index = 0;

  /// The longest side, in physical pixels, a photo is decoded at: the
  /// screen's. A camera photo decoded at full size would take tens of MB.
  int _decodeSide = 0;

  List<File> get _shown => [
    for (final slide in widget.slides)
      if (_ready.contains(slide.path)) slide,
  ];

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _advance?.cancel();
    _advance = Timer.periodic(_slideDuration, (_) {
      if (_shown.length > 1) setState(() => _index++);
    });
  }

  /// A tap: the next photo now, then the usual pace from here.
  void _next() {
    if (_shown.length < 2) return;
    setState(() => _index++);
    _startTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final side = (media.size.longestSide * media.devicePixelRatio).ceil();
    if (side != _decodeSide) {
      _decodeSide = side;
      _ready.clear();
    }
    _loadPending();
  }

  @override
  void didUpdateWidget(_Slideshow old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.slides, widget.slides)) {
      _ready.retainAll(widget.slides.map((f) => f.path));
      _loadPending();
    }
  }

  @override
  void dispose() {
    _advance?.cancel();
    super.dispose();
  }

  ImageProvider _image(File file) => ResizeImage(
    FileImage(file),
    width: _decodeSide,
    height: _decodeSide,
    policy: ResizeImagePolicy.fit,
    allowUpscaling: false,
  );

  /// Decodes every slide that isn't ready (or decoding) yet into the image
  /// cache.
  void _loadPending() {
    for (final slide in widget.slides) {
      final key = slide.path;
      if (_ready.contains(key) || !_loading.add(key)) continue;
      var failed = false;
      precacheImage(
        _image(slide),
        context,
        onError: (_, _) => failed = true,
      ).whenComplete(() {
        _loading.remove(key);
        if (failed || !mounted) return;
        setState(() => _ready.add(key));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown.isEmpty) return widget.fallback;
    final slide = shown[_index % shown.length];
    final still = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _next,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: _fadeDuration,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(slide.path),
              tween: Tween(begin: 1, end: still ? 1 : 1 + _zoom),
              duration: _slideDuration + _fadeDuration,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Image(
                image: _image(slide),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: true,
                // Decoded before it is shown; should the cache have dropped it
                // meanwhile, the panel's own color shows rather than an error.
                errorBuilder: (_, _, _) => const SizedBox.expand(),
              ),
            ),
          ),
          widget.overlay,
        ],
      ),
    );
  }
}

/// The panel without photos: the store's icon in a soft circle, then the
/// welcome message, on the panel's quiet surface color.
class _StorePanel extends StatelessWidget {
  const _StorePanel({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final iconBox = (constraints.biggest.shortestSide * 0.3).clamp(
          96.0,
          200.0,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: const Alignment(0, -0.3),
              child: Container(
                width: iconBox,
                height: iconBox,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  KioskTokens.brandIcon,
                  size: iconBox * 0.5,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
            _WelcomeMessage(title: title, hint: hint, onPhoto: false),
          ],
        );
      },
    );
  }
}

/// "Welcome" and what to do, at the panel's bottom-start corner. Over a photo
/// it sits on a soft dark fade, in white, so it reads on any image.
class _WelcomeMessage extends StatelessWidget {
  const _WelcomeMessage({
    required this.title,
    required this.hint,
    required this.onPhoto,
  });

  final String title;
  final String hint;
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleColor = onPhoto ? Colors.white : scheme.onSurface;
    final hintColor = onPhoto ? Colors.white : scheme.onSurfaceVariant;
    // Over a photo, a soft shadow keeps the white text clear on its lighter
    // patches too.
    final shadows = onPhoto
        ? [Shadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 12)]
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Sized to the panel, so the message keeps its weight on a large
        // kiosk and still fits a small screen.
        final side = constraints.biggest.shortestSide;
        final titleSize = (side * 0.09).clamp(32.0, 64.0);
        final hintSize = (side * 0.04).clamp(18.0, 28.0);
        final titleStyle = theme.textTheme.displayLarge?.copyWith(
          color: titleColor,
          fontSize: titleSize,
          fontWeight: FontWeight.w700,
          height: 1.1,
          shadows: shadows,
        );
        return Align(
          alignment: AlignmentDirectional.bottomStart,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(
              KioskTokens.spaceXL,
              KioskTokens.spaceXXL,
              KioskTokens.spaceXL,
              KioskTokens.spaceXL,
            ),
            decoration: onPhoto
                ? BoxDecoration(
                    // Dark enough under the text to read on a light photo
                    // (white sheets, a pale wall), fading out above it.
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, 0.45, 1],
                      colors: [
                        Colors.black.withValues(alpha: 0),
                        Colors.black.withValues(alpha: 0.5),
                        Colors.black.withValues(alpha: 0.75),
                      ],
                    ),
                  )
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Balanced, so a wrapped line never leaves one word alone.
                BalancedText(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
                const SizedBox(height: KioskTokens.spaceS),
                BalancedText(
                  hint,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: hintColor,
                    fontSize: hintSize,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    shadows: shadows,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The START button: full width, sized to the screen, in sentence case with a
/// forward arrow (mirrored in right-to-left languages). Steady — no glow or
/// pulse; the attract panel above it carries the motion.
class _StartButton extends StatelessWidget {
  const _StartButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  /// The button's height as a share of the screen's shortest side (96 on an
  /// 800-wide tablet), within a comfortable range for any kiosk screen.
  static const double _heightShare = 0.12;
  static const double _minHeight = 80;
  static const double _maxHeight = 128;

  /// The label's size as a share of the button's height.
  static const double _labelShare = 0.36;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = (MediaQuery.sizeOf(context).shortestSide * _heightShare)
        .clamp(_minHeight, _maxHeight);
    final labelSize = height * _labelShare;
    return SizedBox(
      width: double.infinity,
      height: height,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KioskTokens.radiusXLarge),
          ),
          padding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceL),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                style: theme.textTheme.headlineLarge?.copyWith(
                  color: theme.colorScheme.onPrimary,
                  fontSize: labelSize,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
              const SizedBox(width: KioskTokens.spaceS),
              Icon(
                Icons.arrow_forward_rounded,
                size: labelSize * 1.1,
                color: theme.colorScheme.onPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The shopper's language picker: a globe, then each language the kiosk offers
/// written in full in its own script (English · עברית · العربية · Русский), so
/// every shopper spots theirs without reading the others. No flags — they
/// stand for countries, not languages. The pick lasts for the visit only.
class _LanguageSwitcher extends ConsumerWidget {
  const _LanguageSwitcher();

  static const _options = [
    (Locale('en'), 'English'),
    (Locale('he'), 'עברית'),
    (Locale('ar'), 'العربية'),
    (Locale('ru'), 'Русский'),
  ];

  /// Languages written right to left: their button reads that way inside
  /// (the check mark before the name, on its right), whatever the row's order.
  static const _rtlLanguages = {'he', 'ar'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final current = ref.watch(localeControllerProvider);
    // The languages the dashboard offers on this kiosk (all four until the
    // kiosk's settings say otherwise).
    final shown =
        ref
            .watch(kioskControllerProvider.select((s) => s.kiosk?.preferences))
            ?.shownLanguages ??
        KioskPreferences.supportedLanguages;
    final options = [
      for (final option in _options)
        if (shown.contains(option.$1.languageCode)) option,
    ];
    // One language: nothing to switch between.
    if (options.length < 2) return const SizedBox.shrink();
    // A fixed order whatever the current language, so a shopper finds theirs
    // in the same place on every visit.
    return Directionality(
      textDirection: TextDirection.ltr,
      // Shrinks as a whole on a narrow screen rather than wrapping.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(
            KioskTokens.spaceS,
            6,
            6,
            6,
          ),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.language_rounded,
                  size: 24,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: KioskTokens.spaceXS),
              for (final (locale, name) in options)
                _LangChip(
                  label: name,
                  textDirection: _rtlLanguages.contains(locale.languageCode)
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  selected: current.languageCode == locale.languageCode,
                  onTap: () => ref
                      .read(localeControllerProvider.notifier)
                      .setLocale(locale),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({
    required this.label,
    required this.textDirection,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// The direction the language is written in.
  final TextDirection textDirection;
  final bool selected;
  final VoidCallback onTap;

  static const double _minTarget = 48;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A step below the theme's titleLarge (which scales with the screen).
    final titleLarge = Theme.of(context).textTheme.titleLarge;
    final labelStyle = titleLarge?.copyWith(
      fontSize: (titleLarge.fontSize ?? 20) * 0.85,
    );
    final radius = BorderRadius.circular(KioskTokens.radiusMedium);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: KioskTokens.motionFast,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        // The selected one is a raised white button outlined in the main
        // color, clear against the gray track without a solid main-color
        // fill, so START stays the screen's only one.
        decoration: BoxDecoration(
          color: selected ? scheme.surfaceContainerLowest : Colors.transparent,
          borderRadius: radius,
          border: Border.all(
            color: selected ? scheme.primary : Colors.transparent,
            width: 2,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Container(
              // A secondary control: the recommended minimum touch target
              // (48), so it stays easy to hit without rivalling START.
              constraints: const BoxConstraints(
                minWidth: _minTarget,
                minHeight: _minTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: KioskTokens.spaceS,
              ),
              alignment: Alignment.center,
              // A check mark on the selected one, so the choice doesn't rest
              // on color alone.
              child: AnimatedSize(
                duration: KioskTokens.motionFast,
                curve: Curves.easeOutCubic,
                child: Row(
                  textDirection: textDirection,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected) ...[
                      Icon(
                        Icons.check_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: KioskTokens.spaceXS),
                    ],
                    Text(
                      label,
                      style: labelStyle?.copyWith(
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
