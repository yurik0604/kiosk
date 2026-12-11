import 'package:animated_flip_counter/animated_flip_counter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/feedback/feedback_sound.dart';
import '../../../core/format/currency.dart';
import '../../../core/format/percent.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/modal_scale.dart';
import '../../../core/widgets/barcode_scanner_listener.dart';
import '../../../core/widgets/cancel_session_dialog.dart';
import '../../../core/widgets/idle_timeout_detector.dart';
import '../../../core/widgets/idle_warning_dialog.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/domain/catalog_item.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../kiosk/domain/kiosk_scan_mode.dart';
import '../../member/data/member_controller.dart';
import '../../member/presentation/member_lookup_dialog.dart';
import '../../rfid/data/inventory_lifecycle_controller.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../rfid/domain/reader_event.dart';
import '../../rfid/domain/reader_status.dart';
import '../data/session_controller.dart';
import '../data/shopping_bags_provider.dart';
import '../domain/cart_item.dart';
import '../domain/shopping_bag.dart';
import 'product_card.dart';
import '../../../core/widgets/button_label.dart';

class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key});

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  /// After this much wall-clock inactivity, the warning dialog is shown.
  static const Duration _idleTimeout = Duration(minutes: 1);

  /// Guard against re-entrant timeouts firing while the warning is already
  /// on screen.
  bool _warningOpen = false;

  /// The member keypad, opened from the cart, is on screen. Its taps don't
  /// reach this screen's idle detector, so the cart's timer is paused while
  /// it is up — the dialog has its own.
  bool _memberDialogOpen = false;

  /// Cached in [initState] so [dispose] can stop inventory without touching
  /// `ref` — using `ref` once the widget is deactivated is unsafe (the notifier
  /// object itself is stable for the widget's lifetime, so holding it is fine).
  late final InventoryLifecycleController _inventory;

  /// Session generation returned by [InventoryLifecycleController.enter], passed
  /// back to [exit] so a deferred exit that lost the leave→re-enter race no-ops.
  int? _inventoryGeneration;

  /// How items get into this cart, fixed for the visit: a barcode-only kiosk
  /// never starts the reader, and its cart doesn't depend on one.
  late final KioskScanMode _scanMode;

  /// Barcode scans taken by this cart: restarts the idle timer (a scan is
  /// activity, though no screen tap) and flashes the scan indicator.
  int _scanCount = 0;

  @override
  void initState() {
    super.initState();
    _inventory = ref.read(inventoryLifecycleProvider.notifier);
    _scanMode = ref.read(kioskScanModeProvider);
    if (!_scanMode.usesRfidReader) return;
    // The cart is on screen: start (or arm) RFID inventory and bridge decoded
    // tags into the cart. The controller owns all reader I/O; this is just the
    // trigger. Deferred a frame so we don't mutate provider state during the
    // first build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _inventoryGeneration = _inventory.enter();
    });
  }

  /// The USB scanner read [code]: add its item (in every scan mode). While
  /// the idle warning is up the scan is ignored — the shopper answers it first.
  void _onBarcodeScanned(String code) {
    if (_warningOpen) return;
    final outcome = ref
        .read(sessionControllerProvider.notifier)
        .addByBarcode(code);
    setState(() => _scanCount++);
    switch (outcome) {
      case BarcodeScanOutcome.added:
      case BarcodeScanOutcome.bagAdded:
        HapticFeedback.lightImpact();
      case BarcodeScanOutcome.notFound:
        HapticFeedback.heavyImpact();
        ref.read(feedbackSoundProvider).error();
        _showNotFound(code);
    }
  }

  void _showNotFound(String code) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: theme.colorScheme.errorContainer,
          duration: const Duration(seconds: 3),
          content: Row(
            children: [
              Icon(
                Icons.qr_code_scanner_rounded,
                size: 32,
                color: theme.colorScheme.onErrorContainer,
              ),
              const SizedBox(width: KioskTokens.spaceM),
              Expanded(
                child: Text(
                  l10n.barcodeNotFound(code),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  @override
  void dispose() {
    // Left the cart (to payment, home, idle-timeout, …): stop inventory and the
    // tag→cart bridge. Safe to call even if never fully started (idempotent).
    //
    // Deferred with a microtask: exit() mutates provider state (bridge/lifecycle
    // notifiers), which Riverpod forbids during the widget-tree finalize phase
    // that dispose() runs in. Running it just after teardown avoids the "Tried
    // to modify a provider while the widget tree was building" assertion. Uses
    // the cached notifier, so it's safe once the widget is gone. The generation
    // guard makes a fast leave→re-enter race a no-op.
    final inventory = _inventory;
    final gen = _inventoryGeneration;
    if (gen != null) {
      Future(() => inventory.exit(gen));
    }
    super.dispose();
  }

  /// Opens the member keypad over the cart, so a shopper can add their
  /// membership; once attached, the session reprices every line with the
  /// member discount.
  Future<void> _addMember() async {
    if (_memberDialogOpen) return;
    HapticFeedback.selectionClick();
    setState(() => _memberDialogOpen = true);
    try {
      await showMemberLookupDialog(context);
    } finally {
      if (mounted) setState(() => _memberDialogOpen = false);
    }
  }

  Future<void> _onIdleTimeout() async {
    if (_warningOpen) return;
    // setState so the wrapping IdleTimeoutDetector rebuilds with the new
    // `enabled` value — otherwise it never sees the dialog open/close and
    // the idle timer doesn't restart after the user dismisses the warning.
    setState(() => _warningOpen = true);
    try {
      final keepShopping = await showIdleWarningDialog(context);
      if (!mounted) return;
      if (!keepShopping) {
        // User didn't respond — end the session and return to home.
        ref.read(sessionControllerProvider.notifier).reset();
        context.go(AppRoutes.home);
      }
    } finally {
      if (mounted) setState(() => _warningOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A beep for every item that goes into the cart — a tag read, a barcode
    // scan or a bag — as shoppers expect from a self-checkout.
    ref.listen(sessionControllerProvider.select((s) => s.itemCount), (
      previous,
      next,
    ) {
      if (next > (previous ?? 0)) ref.read(feedbackSoundProvider).itemAdded();
    });
    final session = ref.watch(sessionControllerProvider);
    final isMember = ref.watch(
      memberControllerProvider.select((s) => s.isAttached),
    );
    final usesReader = _scanMode.usesRfidReader;
    // The reader is offline, errored, or was disconnected → the kiosk can't
    // scan, so block the cart with an "out of service" overlay until it
    // recovers. `connecting` is intentionally NOT included (transient). A
    // barcode-only kiosk has no reader to wait for.
    final outOfService =
        usesReader &&
        ref.watch(
          rfidReaderControllerProvider.select((s) => s.status.isOutOfService),
        );

    return PopScope(
      canPop: false,
      child: IdleTimeoutDetector(
        // Pause idle tracking while the warning modal is up — the modal owns
        // its own timer at that point. Also paused while out of service: the
        // overlay owns the screen and its own "back to home" action.
        enabled: !_warningOpen && !_memberDialogOpen && !outOfService,
        timeout: _idleTimeout,
        onTimeout: _onIdleTimeout,
        activity: _scanCount,
        child: BarcodeScannerListener(
          onScan: _onBarcodeScanned,
          child: Scaffold(
            body: SafeArea(
              child: Stack(
                children: [
                  Column(
                    children: [
                      _Header(
                        scanMode: _scanMode,
                        scanCount: _scanCount,
                        onSimulateScan: () {
                          HapticFeedback.lightImpact();
                          ref
                              .read(sessionControllerProvider.notifier)
                              .simulateScan();
                        },
                      ),
                      // Once items are in, a shopper who isn't a member yet is
                      // offered to add their membership; it folds away when
                      // one is attached.
                      AnimatedSize(
                        duration: KioskTokens.motionMedium,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: !session.isEmpty && !isMember
                            ? Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  KioskTokens.spaceL,
                                  0,
                                  KioskTokens.spaceL,
                                  KioskTokens.spaceS,
                                ),
                                child: _MemberOfferCard(onTap: _addMember),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      Expanded(
                        child: session.isEmpty
                            ? _EmptyState(scanMode: _scanMode)
                            : _ProductList(items: session.items),
                      ),
                      _Footer(
                        isMember: isMember,
                        onAddMember: _addMember,
                        total: session.total,
                        subtotal: session.subtotalBeforeMemberDiscount,
                        memberDiscountPct: session.memberDiscountPct,
                        memberDiscountAmount: session.memberDiscountAmount,
                        isEmpty: session.isEmpty,
                        itemCount: session.itemCount,
                      ),
                    ],
                  ),
                  if (outOfService)
                    _OutOfServiceOverlay(
                      onBackToHome: () {
                        ref.read(sessionControllerProvider.notifier).reset();
                        context.go(AppRoutes.home);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen blocking overlay shown when the RFID reader is out of service
/// (offline / errored / disconnected). It absorbs all touches so the cart
/// underneath can't be interacted with, and offers a single "back to home"
/// escape so a shopper isn't stranded at a dead kiosk.
class _OutOfServiceOverlay extends StatelessWidget {
  const _OutOfServiceOverlay({required this.onBackToHome});

  final VoidCallback onBackToHome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Positioned.fill(
      // AbsorbPointer isn't needed: an opaque, full-bleed tappable surface
      // already swallows every touch that would reach the cart below.
      child: ColoredBox(
        color: scheme.scrim.withValues(alpha: 0.72),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceXL),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 140,
                  height: 140,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.report_gmailerrorred_rounded,
                    size: 88,
                    color: scheme.onErrorContainer,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceXL),
                Text(
                  l10n.outOfServiceTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displayLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceL),
                Text(
                  l10n.outOfServiceBody,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.92),
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceXXL),
                FilledButton.tonalIcon(
                  onPressed: onBackToHome,
                  icon: const Icon(Icons.home_rounded, size: 28),
                  label: ButtonLabel(
                    l10n.backToHome.toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KioskTokens.spaceXL,
                      vertical: KioskTokens.spaceL,
                    ),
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

class _Header extends ConsumerWidget {
  const _Header({
    required this.scanMode,
    required this.scanCount,
    required this.onSimulateScan,
  });
  final KioskScanMode scanMode;

  /// Barcode scans so far; each new one flashes the barcode indicator.
  final int scanCount;
  final VoidCallback onSimulateScan;

  static const double _appBarHeight = 96;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final member = ref.watch(memberControllerProvider).member;
    final greetingName = member == null
        ? null
        : (member.firstName.isNotEmpty ? member.firstName : member.fullName);
    final titleStyle = Theme.of(context).textTheme.displayMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
      height: 1.0,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      child: SizedBox(
        height: _appBarHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    greetingName != null
                        ? Icons.card_membership_rounded
                        : Icons.shopping_basket_rounded,
                    size: 64,
                    color: greetingName != null
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: KioskTokens.spaceM),
                  Flexible(
                    child: Text(
                      greetingName != null
                          ? l10n.memberWelcome(greetingName)
                          : l10n.yourBag,
                      style: titleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Manual "simulate scan" insert button — hidden for now; will be
                // re-enabled behind a config flag.
                // _SimulateScanButton(onPressed: onSimulateScan),
                // const SizedBox(width: KioskTokens.spaceS),
                if (scanMode.usesRfidReader)
                  _ScanIndicator()
                else
                  _BarcodeIndicator(scanCount: scanCount),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Kept for re-enabling behind a config flag (currently hidden in the header).
// ignore: unused_element
class _SimulateScanButton extends StatelessWidget {
  const _SimulateScanButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.simulateScan,
      child: Material(
        color: scheme.tertiary,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Icon(
              Icons.touch_app_rounded,
              color: scheme.onTertiary,
              size: 28,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanIndicator extends ConsumerStatefulWidget {
  @override
  ConsumerState<_ScanIndicator> createState() => _ScanIndicatorState();
}

class _ScanIndicatorState extends ConsumerState<_ScanIndicator>
    with TickerProviderStateMixin {
  /// Outer box, sized to contain the largest pulse ring.
  static const double _boxSize = 64;

  /// The solid status badge.
  static const double _badgeSize = 40;
  static const double _iconSize = 22;

  /// How far the pulse rings / tag-read flash grow beyond the badge.
  static const double _pulseGrowth = 20;
  static const double _flashGrowth = 16;

  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final AnimationController _flashController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  ProviderSubscription<AsyncValue<ReaderEvent>>? _eventSub;

  @override
  void initState() {
    super.initState();
    _syncAnimations(ref.read(rfidReaderControllerProvider).status);
    _eventSub = ref.listenManual<AsyncValue<ReaderEvent>>(
      rfidReaderEventsProvider,
      (_, next) {
        final ev = next.value;
        if (ev is ReaderTagsEvent && ev.tags.isNotEmpty) {
          _flashController.forward(from: 0);
        }
      },
    );
  }

  @override
  void dispose() {
    _eventSub?.close();
    _pulseController.dispose();
    _spinController.dispose();
    _flashController.dispose();
    super.dispose();
  }

  void _syncAnimations(ReaderStatus status) {
    if (status == ReaderStatus.reading) {
      if (!_pulseController.isAnimating) _pulseController.repeat();
    } else {
      _pulseController.stop();
      _pulseController.value = 0;
    }
    if (status == ReaderStatus.connecting) {
      if (!_spinController.isAnimating) _spinController.repeat();
    } else {
      _spinController.stop();
      _spinController.value = 0;
    }
  }

  ({Color ring, Color bg, Color fg, IconData icon}) _visualsFor(
    ReaderStatus status,
    ColorScheme scheme,
  ) {
    switch (status) {
      case ReaderStatus.reading:
        return (
          ring: const Color(0xFF2E7D32),
          bg: const Color(0xFFC8E6C9),
          fg: const Color(0xFF1B5E20),
          icon: Icons.sensors_rounded,
        );
      case ReaderStatus.connected:
      case ReaderStatus.idle:
        return (
          ring: scheme.primary,
          bg: scheme.primaryContainer,
          fg: scheme.onPrimaryContainer,
          icon: Icons.sensors_rounded,
        );
      case ReaderStatus.connecting:
        return (
          ring: const Color(0xFFB8860B),
          bg: const Color(0xFFFFE0B2),
          fg: const Color(0xFF8B5A00),
          icon: Icons.sync_rounded,
        );
      case ReaderStatus.error:
        return (
          ring: scheme.error,
          bg: scheme.errorContainer,
          fg: scheme.onErrorContainer,
          icon: Icons.error_outline_rounded,
        );
      case ReaderStatus.offline:
      case ReaderStatus.disconnected:
        return (
          ring: scheme.outline,
          bg: scheme.surfaceContainerHigh,
          fg: scheme.onSurfaceVariant,
          icon: Icons.sensors_off_rounded,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = ref.watch(
      rfidReaderControllerProvider.select((s) => s.status),
    );
    _syncAnimations(status);
    final visuals = _visualsFor(status, scheme);
    final isReading = status == ReaderStatus.reading;
    final isConnecting = status == ReaderStatus.connecting;

    return Tooltip(
      message: _tooltipFor(status),
      child: SizedBox(
        width: _boxSize,
        height: _boxSize,
        child: AnimatedBuilder(
          animation: Listenable.merge([
            _pulseController,
            _spinController,
            _flashController,
          ]),
          builder: (context, _) => Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (isReading)
                for (int i = 0; i < 3; i++)
                  Opacity(
                    opacity: (1 - ((_pulseController.value + i / 3) % 1)).clamp(
                      0.0,
                      0.6,
                    ),
                    child: Container(
                      width:
                          _badgeSize +
                          ((_pulseController.value + i / 3) % 1) * _pulseGrowth,
                      height:
                          _badgeSize +
                          ((_pulseController.value + i / 3) % 1) * _pulseGrowth,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: visuals.ring, width: 2),
                      ),
                    ),
                  ),
              if (_flashController.value > 0)
                Container(
                  width: _badgeSize + _flashController.value * _flashGrowth,
                  height: _badgeSize + _flashController.value * _flashGrowth,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: visuals.ring.withValues(
                      alpha: (1 - _flashController.value) * 0.35,
                    ),
                  ),
                ),
              Container(
                width: _badgeSize,
                height: _badgeSize,
                decoration: BoxDecoration(
                  color: visuals.bg,
                  shape: BoxShape.circle,
                ),
                child: Transform.rotate(
                  angle: isConnecting ? _spinController.value * 2 * 3.1416 : 0,
                  child: Icon(visuals.icon, color: visuals.fg, size: _iconSize),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _tooltipFor(ReaderStatus status) {
    switch (status) {
      case ReaderStatus.reading:
        return 'RFID reading';
      case ReaderStatus.connected:
      case ReaderStatus.idle:
        return 'RFID connected';
      case ReaderStatus.connecting:
        return 'RFID connecting…';
      case ReaderStatus.error:
        return 'RFID error';
      case ReaderStatus.offline:
        return 'RFID offline';
      case ReaderStatus.disconnected:
        return 'RFID disconnected';
    }
  }
}

/// The header badge of a barcode-only cart: a scanner glyph that flashes on
/// every scan (in place of the RFID reader's status badge).
class _BarcodeIndicator extends StatefulWidget {
  const _BarcodeIndicator({required this.scanCount});

  final int scanCount;

  @override
  State<_BarcodeIndicator> createState() => _BarcodeIndicatorState();
}

class _BarcodeIndicatorState extends State<_BarcodeIndicator>
    with SingleTickerProviderStateMixin {
  static const double _boxSize = 64;
  static const double _badgeSize = 40;
  static const double _iconSize = 22;
  static const double _flashGrowth = 16;

  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void didUpdateWidget(_BarcodeIndicator old) {
    super.didUpdateWidget(old);
    if (widget.scanCount != old.scanCount) _flash.forward(from: 0);
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.barcodeScanReady,
      child: SizedBox(
        width: _boxSize,
        height: _boxSize,
        child: AnimatedBuilder(
          animation: _flash,
          builder: (context, _) => Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (_flash.value > 0)
                Container(
                  width: _badgeSize + _flash.value * _flashGrowth,
                  height: _badgeSize + _flash.value * _flashGrowth,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.primary.withValues(
                      alpha: (1 - _flash.value) * 0.35,
                    ),
                  ),
                ),
              Container(
                width: _badgeSize,
                height: _badgeSize,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.qr_code_scanner_rounded,
                  color: scheme.onPrimaryContainer,
                  size: _iconSize,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatefulWidget {
  const _EmptyState({required this.scanMode});

  /// A barcode-only kiosk asks the shopper to scan each item instead of
  /// placing them in the RFID bin.
  final KioskScanMode scanMode;

  @override
  State<_EmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<_EmptyState> {
  static const _hintImageAsset = 'assets/images/rfid_bin_hint.png';
  static const double _illustrationSize = 320;

  bool _hintImageAvailable = false;

  @override
  void initState() {
    super.initState();
    if (widget.scanMode.usesRfidReader) _resolveHintImage();
  }

  void _resolveHintImage() {
    const provider = AssetImage(_hintImageAsset);
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      if (mounted) setState(() => _hintImageAvailable = true);
      stream.removeListener(listener);
    }, onError: (_, _) => stream.removeListener(listener));
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final usesReader = widget.scanMode.usesRfidReader;
    final Widget illustration = _hintImageAvailable
        ? Image.asset(_hintImageAsset, fit: BoxFit.contain)
        : DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              usesReader
                  ? Icons.shopping_basket_rounded
                  : Icons.qr_code_scanner_rounded,
              size: _illustrationSize * 0.5,
              color: scheme.onSurfaceVariant,
            ),
          );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(KioskTokens.spaceXL),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: _illustrationSize,
              height: _illustrationSize,
              child: illustration,
            ),
            const SizedBox(height: KioskTokens.spaceXL),
            Text(
              l10n.bagEmpty,
              style: Theme.of(
                context,
              ).textTheme.displayLarge?.copyWith(fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: KioskTokens.spaceL),
            Text(
              usesReader ? l10n.bagEmptyHint : l10n.bagEmptyHintBarcode,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductList extends ConsumerWidget {
  const _ProductList({required this.items});
  final List<CartItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ModalScale.of(context);
    return ListView.separated(
      // The sides stay at full size to line up with the footer.
      padding: EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceL,
        vertical: s(KioskTokens.spaceS),
      ),
      itemCount: items.length,
      separatorBuilder: (context, index) =>
          SizedBox(height: s(KioskTokens.spaceS)),
      itemBuilder: (_, index) {
        final item = items[index];
        return ProductCard(
          key: ValueKey(item.lineId),
          item: item,
          onRemove: () => ref
              .read(sessionControllerProvider.notifier)
              .removeItem(item.lineId),
        );
      },
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer({
    required this.isMember,
    required this.onAddMember,
    required this.total,
    required this.subtotal,
    required this.memberDiscountPct,
    required this.memberDiscountAmount,
    required this.isEmpty,
    required this.itemCount,
  });

  /// A club member is attached; otherwise the pay confirmation offers to add
  /// one through [onAddMember].
  final bool isMember;
  final Future<void> Function() onAddMember;
  final double total;
  final double subtotal;
  final double memberDiscountPct;
  final double memberDiscountAmount;
  final bool isEmpty;
  final int itemCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );
    final hasMemberDiscount =
        memberDiscountPct > 0 && memberDiscountAmount > 0.005;
    final hasAnyDiscount = hasMemberDiscount;
    final titleLarge = Theme.of(context).textTheme.titleLarge;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceM,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(KioskTokens.radiusLarge),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 24,
            spreadRadius: 0,
            offset: const Offset(0, -8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            spreadRadius: 0,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasAnyDiscount) ...[
            // Subtotal + discount lines. The amounts share one IntrinsicWidth
            // column, end-aligned so every amount hugs the panel's trailing edge
            // (decimals line up), while the titles align on the opposite edge
            // above the "Total" title.
            _TotalsBreakdown(
              rows: [
                (
                  label: Text(
                    l10n.subtotal,
                    style: titleLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  amount: Currency.ltr(
                    Text(
                      fmt.format(subtotal),
                      style: titleLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                ),
                if (hasMemberDiscount)
                  (
                    label: Text(
                      l10n.memberDiscountLineLabel(
                        formatPercent(memberDiscountPct),
                      ),
                      style: titleLarge?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    amount: Currency.ltr(
                      Text(
                        fmt.format(memberDiscountAmount, signed: true),
                        style: titleLarge?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: KioskTokens.spaceS),
          ],
          Builder(
            builder: (context) {
              final totalStyle = Theme.of(context).textTheme.displayLarge
                  ?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                  );
              // Pin the flip counter to a constant height so its rolling digits
              // (which briefly report a taller/shorter footprint mid-animation)
              // can't reflow the row or resize the totals panel — that reflow is
              // what caused the flicker + card-height jumping. The height is the
              // style's own line height (fontSize * height), so the number still
              // occupies exactly one line.
              final counterHeight =
                  (totalStyle?.fontSize ?? 0) * (totalStyle?.height ?? 1.0);
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                // Center, not baseline: AnimatedFlipCounter's baseline shifts
                // frame-to-frame while rolling, and a baseline-aligned row
                // re-lays-out on every one of those shifts.
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // The "Total" title, with the cart's item count as a muted
                  // caption under it (same tone as the subtotal lines above).
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.total,
                          style: Theme.of(context).textTheme.displayMedium
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w900,
                              ),
                        ),
                        if (itemCount > 0)
                          Text(
                            l10n.itemsCount(itemCount),
                            style: titleLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  // Rolling "flip counter" animation for the total, matching the
                  // count-analytics gauge in the app: the digits roll up/down to
                  // the new value instead of the whole string cross-fading.
                  // Forced LTR so the symbol prefix always leads in RTL locales.
                  SizedBox(
                    height: counterHeight,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: AnimatedFlipCounter(
                        value: total,
                        prefix: fmt.symbol,
                        fractionDigits: 2,
                        thousandSeparator: ',',
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        textStyle: totalStyle,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: KioskTokens.spaceM),
          // Adds its own bottom gap, so a kiosk without bags leaves none.
          const _BagOffer(),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _confirmCancel(context, ref),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  child: ButtonLabel(l10n.cancel.toUpperCase()),
                ),
              ),
              const SizedBox(width: KioskTokens.spaceS),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: isEmpty
                      ? null
                      : () => _confirmQuantity(context, ref),
                  child: ButtonLabel(l10n.checkout.toUpperCase()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showCancelSessionDialog(context);
    if (confirmed && context.mounted) {
      ref.read(sessionControllerProvider.notifier).reset();
      context.go(AppRoutes.home);
    }
  }

  Future<void> _confirmQuantity(BuildContext context, WidgetRef ref) async {
    HapticFeedback.lightImpact();
    final session = ref.read(sessionControllerProvider);
    final bagCount = session.bagCount;
    final nonBagCount = itemCount - bagCount;
    // Only a kiosk that offers bags asks about them.
    final offersBags = ref.read(shoppingBagsProvider).isNotEmpty;

    final result = await showDialog<_ConfirmQtyResult>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _ConfirmQtyDialog(
        itemCount: nonBagCount,
        bagCount: bagCount,
        offersBags: offersBags,
        offersMembership: !isMember,
      ),
    );
    if (!context.mounted) return;
    switch (result) {
      case _ConfirmQtyResult.confirmed:
        HapticFeedback.mediumImpact();
        context.go(AppRoutes.checkout);
      case _ConfirmQtyResult.addBag:
        HapticFeedback.selectionClick();
        _showBagPicker(context);
      case _ConfirmQtyResult.addMember:
        // The shopper was on the way to pay: back to the confirmation once
        // the keypad closes, now with the member prices if one was added.
        await onAddMember();
        if (context.mounted) await _confirmQuantity(context, ref);
      case _ConfirmQtyResult.back:
      case null:
        break;
    }
  }
}

/// The subtotal + discount lines of the totals panel, laid out as a two-column
/// [Table]. The amounts form one [IntrinsicColumnWidth] column, end-aligned so
/// they hug the panel's trailing edge (decimals line up); the titles sit in the
/// flexible first column, start-aligned on the same edge as the "Total" title.
class _TotalsBreakdown extends StatelessWidget {
  const _TotalsBreakdown({required this.rows});

  final List<({Widget label, Widget amount})> rows;

  @override
  Widget build(BuildContext context) {
    return Table(
      columnWidths: const {0: FlexColumnWidth(), 1: IntrinsicColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (var i = 0; i < rows.length; i++)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsetsDirectional.only(
                  top: i == 0 ? 0 : KioskTokens.spaceXS,
                  end: KioskTokens.spaceM,
                ),
                // Start-align so every price title lines up on the same edge as
                // the "Total" title in the row below.
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: rows[i].label,
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  top: i == 0 ? 0 : KioskTokens.spaceXS,
                ),
                // Amounts are LTR currency strings (₪465.00). Align them so
                // their *right* edge — the decimals / cents end — is flush with
                // the widest amount's right edge, and the narrower discounts sit
                // directly under the original price with no trailing gap. In the
                // panel's RTL flow the right edge is the directional start; in
                // LTR it is the end. Resolve against an explicit LTR
                // directionality so this reads as "align right" in both.
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: rows[i].amount,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

enum _ConfirmQtyResult { confirmed, back, addBag, addMember }

/// "Confirm your bag" before payment. The number of items the shopper must
/// check in the bin is the dialog's centerpiece ([_ConfirmQtyCount]); bags are
/// one quiet line under it ([_ConfirmBagLine]). Kept at full size on compact
/// screens too: the count is what the shopper must see.
class _ConfirmQtyDialog extends StatelessWidget {
  const _ConfirmQtyDialog({
    required this.itemCount,
    required this.bagCount,
    required this.offersBags,
    required this.offersMembership,
  });

  /// Items in the cart, bags not included.
  final int itemCount;
  final int bagCount;

  /// Whether the kiosk offers bags; when it does and none was added, the
  /// dialog offers to add one.
  final bool offersBags;

  /// No member is attached: a last reminder card offers to add one.
  final bool offersMembership;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    Widget actionButton({
      required String label,
      required _ConfirmQtyResult result,
      required bool primary,
    }) {
      final foreground = primary ? scheme.onPrimary : scheme.onSurface;
      return SizedBox(
        height: KioskTokens.touchTargetLarge,
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(result),
          style: FilledButton.styleFrom(
            backgroundColor: primary ? null : scheme.surfaceContainerHigh,
            foregroundColor: foreground,
            minimumSize: Size.zero,
            padding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceL),
          ),
          child: ButtonLabel(
            label.toUpperCase(),
            style: TextStyle(
              color: foreground,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceXL,
        vertical: KioskTokens.spaceL,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
      ),
      backgroundColor: scheme.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceL,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.confirmQtyTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Center(child: _ConfirmQtyCount(count: itemCount)),
              const SizedBox(height: KioskTokens.spaceL),
              Text(
                l10n.confirmQtyBody(itemCount),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              if (bagCount > 0 || offersBags) ...[
                const SizedBox(height: KioskTokens.spaceM),
                _ConfirmBagLine(
                  bagCount: bagCount,
                  onAddBag: () =>
                      Navigator.of(context).pop(_ConfirmQtyResult.addBag),
                ),
              ],
              if (offersMembership) ...[
                const SizedBox(height: KioskTokens.spaceS),
                _MemberOfferCard(
                  onTap: () =>
                      Navigator.of(context).pop(_ConfirmQtyResult.addMember),
                ),
              ],
              const SizedBox(height: KioskTokens.spaceXL),
              actionButton(
                label: l10n.confirmQtyConfirm,
                result: _ConfirmQtyResult.confirmed,
                primary: true,
              ),
              const SizedBox(height: KioskTokens.spaceS),
              actionButton(
                label: l10n.confirmQtyBack,
                result: _ConfirmQtyResult.back,
                primary: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The number of items to check, as a large solid badge with "Items" under
/// the number, ringed in a lighter tint so it reads first in the dialog.
class _ConfirmQtyCount extends StatelessWidget {
  const _ConfirmQtyCount({required this.count});

  static const double _diameter = 200;

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Semantics(
      label: l10n.confirmQtyBody(count),
      excludeSemantics: true,
      child: Container(
        width: _diameter,
        height: _diameter,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
          border: Border.all(
            color: scheme.primaryContainer,
            width: 10,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.30),
              blurRadius: 32,
              spreadRadius: -4,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Shrinks a 3-digit count to stay inside the circle.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KioskTokens.spaceM,
                ),
                child: Text(
                  '$count',
                  style: theme.textTheme.displayLarge?.copyWith(
                    color: scheme.onPrimary,
                    fontSize: 112,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    height: 1,
                  ),
                ),
              ),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            Text(
              l10n.confirmQtyItemsSection,
              style: theme.textTheme.titleLarge?.copyWith(
                color: scheme.onPrimary.withValues(alpha: 0.85),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bags under the item count: one quiet line with how many were added,
/// or — when none was — a reminder card ("No bag added yet — tap to add"),
/// in the warm secondary tint so it reads as a gentle nudge, not as one of the
/// dialog's action buttons. The whole card adds a bag.
class _ConfirmBagLine extends StatelessWidget {
  const _ConfirmBagLine({required this.bagCount, required this.onAddBag});

  final int bagCount;
  final VoidCallback onAddBag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    if (bagCount == 0) {
      final accent = scheme.secondary;
      final radius = BorderRadius.circular(KioskTokens.radiusMedium);
      return Semantics(
        button: true,
        label: '${l10n.confirmQtyNoBagTitle}. ${l10n.confirmQtyNoBagHint}',
        excludeSemantics: true,
        child: Material(
          color: accent.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onAddBag,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KioskTokens.spaceS,
                vertical: KioskTokens.spaceS,
              ),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.shopping_bag_rounded,
                      size: 30,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: KioskTokens.spaceS),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.confirmQtyNoBagTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.confirmQtyNoBagHint,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: KioskTokens.spaceS),
                  // The visible "+ Add" cue; the tap is the card's.
                  Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(
                      horizontal: KioskTokens.spaceS,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_rounded,
                          size: 26,
                          color: scheme.onPrimary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          l10n.confirmQtyAddBagAction,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.shopping_bag_rounded, size: 28, color: scheme.primary),
        const SizedBox(width: KioskTokens.spaceXS),
        Flexible(
          child: Text(
            l10n.confirmQtyBagsLabel(bagCount),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// "Club member? Add your phone number to get your member discount": invites
/// a shopper who isn't a member yet to add their membership — above the cart
/// list, and once more in the pay confirmation. Drawn like the confirmation's
/// bag reminder (a tinted card with a solid "+ Add" cue), in the primary tint
/// so it reads as an offer rather than a warning. The whole card is the tap.
class _MemberOfferCard extends StatelessWidget {
  const _MemberOfferCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final radius = BorderRadius.circular(KioskTokens.radiusMedium);
    return Semantics(
      button: true,
      label: '${l10n.memberOfferTitle} ${l10n.memberOfferBody}',
      excludeSemantics: true,
      child: Material(
        color: scheme.primaryContainer,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceS),
            child: Row(
              children: [
                Container(
                  width: KioskTokens.touchTargetSmall,
                  height: KioskTokens.touchTargetSmall,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.card_membership_rounded,
                    size: 30,
                    color: scheme.onPrimary,
                  ),
                ),
                const SizedBox(width: KioskTokens.spaceS),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.memberOfferTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.memberOfferBody,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: KioskTokens.spaceS),
                // The visible "+ Add" cue; the tap is the card's.
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(
                    horizontal: KioskTokens.spaceS,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        size: 26,
                        color: scheme.onPrimary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.memberOfferAction,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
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

/// The most bag types offered as pills in the footer row. More than this — or
/// too little width for each — falls back to [_BagTile], which opens the
/// picker.
const _maxInlineBagTypes = 3;

/// Width kept for the row's "Need a bag?" question.
const _bagRowTitleWidth = 160.0;

/// The narrowest a bag pill may be and still show a readable name and price.
const _minBagPillWidth = 190.0;

/// Height of the footer's bag row: a bag pill at the kiosk's small touch
/// target, the same whether the pill offers a bag or holds a count.
const _bagPillHeight = KioskTokens.touchTargetSmall;

/// Opens the [_BagPickerSheet], where every offered bag has its own stepper.
void _showBagPicker(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => const _BagPickerSheet(),
  );
}

/// The footer's shopping-bag offer, following the self-checkout pattern: the
/// bags sit next to the total, each is added with a single tap, and declining
/// takes no action at all (the confirm dialog reminds once if none was added).
///
/// When every offered bag fits on one row, each is a pill in
/// [_InlineBagOffer]; otherwise [_BagTile] opens the [_BagPickerSheet].
/// Takes no space when the kiosk offers no bags.
class _BagOffer extends ConsumerWidget {
  const _BagOffer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bags = ref.watch(shoppingBagsProvider);
    if (bags.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: KioskTokens.spaceM),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pillsWidth =
              constraints.maxWidth -
              2 * _InlineBagOffer.padding -
              _bagRowTitleWidth -
              bags.length * _InlineBagOffer.gap;
          final pillMaxWidth = pillsWidth / bags.length;
          final fitsInline =
              bags.length <= _maxInlineBagTypes &&
              pillMaxWidth >= _minBagPillWidth;
          return fitsInline
              ? _InlineBagOffer(bags: bags, pillMaxWidth: pillMaxWidth)
              : _BagTile(bags: bags);
        },
      ),
    );
  }
}

/// The card the bag offer sits on; tinted and lifted once a bag is in the
/// cart, so the shopper sees their answer was taken.
class _BagPanel extends StatelessWidget {
  const _BagPanel({required this.hasBags, required this.child});

  final bool hasBags;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(KioskTokens.radiusLarge);
    return AnimatedContainer(
      duration: KioskTokens.motionFast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: hasBags
              ? [
                  Color.alphaBlend(
                    scheme.primary.withValues(alpha: 0.10),
                    scheme.surface,
                  ),
                  Color.alphaBlend(
                    scheme.primary.withValues(alpha: 0.04),
                    scheme.surface,
                  ),
                ]
              : [scheme.surface, scheme.surface],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: hasBags ? 0.18 : 0.06),
            blurRadius: hasBags ? 28 : 18,
            spreadRadius: hasBags ? -4 : -6,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: borderRadius),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// One slim row: "Need a bag?" (or how many were added) on one side, a
/// [_BagPill] per bag type on the other.
class _InlineBagOffer extends ConsumerWidget {
  const _InlineBagOffer({required this.bags, required this.pillMaxWidth});

  /// Inner padding of the panel.
  static const double padding = KioskTokens.spaceS;

  /// Space before each bag pill.
  static const double gap = KioskTokens.spaceXS;

  final List<ShoppingBag> bags;

  /// The widest a pill may grow; a longer bag name is cut short. The question
  /// keeps the rest of the row.
  final double pillMaxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );
    final bagCount = ref.watch(
      sessionControllerProvider.select((s) => s.bagCount),
    );
    final hasBags = bagCount > 0;

    return _BagPanel(
      hasBags: hasBags,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: padding,
          vertical: KioskTokens.spaceXS + 4,
        ),
        child: Row(
          children: [
            Icon(
              hasBags
                  ? Icons.shopping_bag_rounded
                  : Icons.shopping_bag_outlined,
              color: scheme.primary,
              size: 30,
            ),
            const SizedBox(width: KioskTokens.spaceXS),
            Expanded(
              child: Text(
                hasBags
                    ? l10n.confirmQtyBagsLabel(bagCount)
                    : l10n.bagTileTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final bag in bags) ...[
              const SizedBox(width: gap),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: pillMaxWidth),
                child: AnimatedSize(
                  duration: KioskTokens.motionFast,
                  curve: Curves.easeOut,
                  child: _BagPill(bag: bag, fmt: fmt),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One bag type as a pill. Offering it: a light "+ name price" button that
/// adds a bag. Once one is in: solid, "− count × name +".
class _BagPill extends ConsumerWidget {
  const _BagPill({required this.bag, required this.fmt});

  final ShoppingBag bag;
  final CurrencyFormat fmt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final count = ref.watch(
      sessionControllerProvider.select((s) => s.countOfBagBarcode(bag.barcode)),
    );
    final selected = count > 0;
    final foreground = selected ? scheme.onPrimary : scheme.primary;
    final labelStyle = theme.textTheme.titleMedium?.copyWith(
      color: selected ? scheme.onPrimary : scheme.onSurface,
      fontWeight: FontWeight.w700,
    );

    void add() {
      HapticFeedback.selectionClick();
      ref.read(sessionControllerProvider.notifier).addBag(bag);
    }

    void remove() {
      HapticFeedback.selectionClick();
      ref.read(sessionControllerProvider.notifier).removeBag(bag.barcode);
    }

    final Widget content;
    if (selected) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BagPillIconButton(
            icon: Icons.remove_rounded,
            tooltip: l10n.bagTileDecrease,
            color: foreground,
            onPressed: remove,
          ),
          // The count is its own badge, not part of the name's text, so it
          // stays in place whatever direction the name is written in.
          Container(
            constraints: const BoxConstraints(minWidth: 28),
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: scheme.onPrimary,
            ),
            child: Text(
              '$count',
              style: labelStyle?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              bag.displayName(Localizations.localeOf(context)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          _BagPillIconButton(
            icon: Icons.add_rounded,
            tooltip: l10n.bagTileIncrease,
            color: foreground,
            onPressed: add,
          ),
        ],
      );
    } else {
      content = InkWell(
        onTap: add,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: KioskTokens.spaceS - 4,
            end: KioskTokens.spaceS,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_rounded, color: foreground, size: 26),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  bag.displayName(Localizations.localeOf(context)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
              const SizedBox(width: KioskTokens.spaceXS),
              Text(
                fmt.format(bag.item.price),
                maxLines: 1,
                style: labelStyle?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Semantics(
      button: !selected,
      label: selected ? null : l10n.bagTileIncrease,
      child: AnimatedContainer(
        duration: KioskTokens.motionFast,
        curve: Curves.easeOut,
        height: _bagPillHeight,
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: selected
              ? scheme.primary
              : scheme.primary.withValues(alpha: 0.08),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );
  }
}

/// A − or + inside a selected [_BagPill]: a full-height tap area around a
/// small icon, so the pill stays slim but the target stays kiosk-sized.
class _BagPillIconButton extends StatelessWidget {
  const _BagPillIconButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 48,
          height: _bagPillHeight,
          child: Icon(icon, color: color, size: 28),
        ),
      ),
    );
  }
}

/// The bag offer when the bags don't fit inline: "Need a bag?" with the
/// lowest price and an explicit Add (or Edit, once bags are in) button.
/// Tapping anywhere on it opens the [_BagPickerSheet].
class _BagTile extends ConsumerWidget {
  const _BagTile({required this.bags});

  final List<ShoppingBag> bags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );
    final cheapest = bags
        .map((b) => b.item.price)
        .reduce((a, b) => a < b ? a : b);
    final bagCount = ref.watch(
      sessionControllerProvider.select((s) => s.bagCount),
    );
    final hasBags = bagCount > 0;

    void open() {
      HapticFeedback.selectionClick();
      _showBagPicker(context);
    }

    return _BagPanel(
      hasBags: hasBags,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: KioskTokens.spaceS),
          child: Row(
            children: [
              _BagTileIcon(hasBags: hasBags),
              const SizedBox(width: KioskTokens.spaceS),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hasBags
                          ? l10n.confirmQtyBagsLabel(bagCount)
                          : l10n.bagTileTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.bagTileFromPrice(fmt.format(cheapest)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KioskTokens.spaceS),
              hasBags
                  ? OutlinedButton.icon(
                      onPressed: open,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          0,
                          KioskTokens.touchTargetSmall,
                        ),
                        padding: _bagTileButtonPadding,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.edit_rounded),
                      label: ButtonLabel(l10n.bagTileEdit),
                    )
                  : FilledButton.icon(
                      onPressed: open,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(
                          0,
                          KioskTokens.touchTargetSmall,
                        ),
                        padding: _bagTileButtonPadding,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.add_rounded),
                      label: ButtonLabel(l10n.bagTileAdd),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

const _bagTileButtonPadding = EdgeInsets.symmetric(
  horizontal: KioskTokens.spaceM,
  vertical: KioskTokens.spaceXS,
);

class _BagTileIcon extends StatelessWidget {
  const _BagTileIcon({required this.hasBags});

  final bool hasBags;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: KioskTokens.motionFast,
      curve: Curves.easeOut,
      width: 88,
      height: 88,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: hasBags
              ? [scheme.primary, scheme.primary.withValues(alpha: 0.82)]
              : [
                  scheme.primaryContainer,
                  Color.alphaBlend(
                    scheme.primary.withValues(alpha: 0.08),
                    scheme.primaryContainer,
                  ),
                ],
        ),
        borderRadius: const BorderRadiusDirectional.horizontal(
          start: Radius.circular(KioskTokens.radiusLarge),
        ).resolve(Directionality.of(context)),
      ),
      child: Icon(
        hasBags ? Icons.shopping_bag_rounded : Icons.shopping_bag_outlined,
        color: hasBags ? scheme.onPrimary : scheme.onPrimaryContainer,
        size: 48,
      ),
    );
  }
}

/// Modal bottom sheet listing every offered bag type with a
/// photo, name, price, and per-variant stepper. Tapping a card's +/- adds
/// or removes that specific SKU from the cart immediately — the sheet is
/// purely a navigational surface, no "save" step is needed since changes
/// are already applied to the session.
class _BagPickerSheet extends ConsumerWidget {
  const _BagPickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final fmt = CurrencyFormat.of(
      Localizations.localeOf(context).toString(),
      name: 'ILS',
    );

    final bags = ref.watch(shoppingBagsProvider);

    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(KioskTokens.radiusLarge),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KioskTokens.spaceL,
                KioskTokens.spaceL,
                KioskTokens.spaceL,
                KioskTokens.spaceM,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.bagPickerTitle,
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: KioskTokens.spaceXS),
                        Text(
                          l10n.bagPickerSubtitle,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: KioskTokens.spaceS),
                  IconButton(
                    tooltip: l10n.bagPickerClose,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).pop();
                    },
                    icon: Icon(
                      Icons.close_rounded,
                      size: 32,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(KioskTokens.spaceL),
                itemCount: bags.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: KioskTokens.spaceM),
                itemBuilder: (_, index) =>
                    _BagVariantCard(bag: bags[index], fmt: fmt, l10n: l10n),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  KioskTokens.spaceL,
                  KioskTokens.spaceS,
                  KioskTokens.spaceL,
                  KioskTokens.spaceL,
                ),
                child: SizedBox(
                  height: KioskTokens.touchTargetLarge,
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      Navigator.of(context).pop();
                    },
                    style: FilledButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    child: ButtonLabel(
                      l10n.bagPickerDone.toUpperCase(),
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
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

class _BagVariantCard extends ConsumerWidget {
  const _BagVariantCard({
    required this.bag,
    required this.fmt,
    required this.l10n,
  });

  final ShoppingBag bag;
  final CurrencyFormat fmt;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = bag.item;
    final count = ref.watch(
      sessionControllerProvider.select((s) => s.countOfBagBarcode(bag.barcode)),
    );
    final hasCount = count > 0;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
        border: Border.all(
          color: hasCount
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.6),
          width: hasCount ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: hasCount ? 0.14 : 0.05),
            blurRadius: hasCount ? 24 : 14,
            spreadRadius: -6,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(KioskTokens.spaceM),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 1,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          KioskTokens.radiusMedium,
                        ),
                        child: _BagImage(item: item, iconSize: 72),
                      ),
                    ),
                  ),
                  const SizedBox(width: KioskTokens.spaceM),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          bag.displayName(Localizations.localeOf(context)),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineLarge?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                        if (item.description.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            item.description,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                        const SizedBox(height: KioskTokens.spaceS),
                        Text(
                          l10n.bagTileEach(fmt.format(item.price)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: KioskTokens.spaceM),
            SizedBox(
              width: double.infinity,
              child: _BagStepper(
                count: count,
                canRemove: hasCount,
                fullWidth: true,
                onAdd: () {
                  HapticFeedback.selectionClick();
                  ref.read(sessionControllerProvider.notifier).addBag(bag);
                },
                onRemove: () {
                  HapticFeedback.selectionClick();
                  ref
                      .read(sessionControllerProvider.notifier)
                      .removeBag(bag.barcode);
                },
                decreaseLabel: l10n.bagTileDecrease,
                increaseLabel: l10n.bagTileIncrease,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A bag's photo on the neutral image placeholder (as product cards show
/// theirs), or a bag icon when it has none or the photo fails to load.
class _BagImage extends StatelessWidget {
  const _BagImage({required this.item, required this.iconSize});

  final CatalogItem item;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Icon(
        Icons.shopping_bag_outlined,
        size: iconSize,
        color: KioskTokens.imagePlaceholderIcon,
      ),
    );
    return ColoredBox(
      color: KioskTokens.imagePlaceholder,
      child: item.imgUrl.isEmpty
          ? fallback
          : Image.network(
              item.imgUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
              loadingBuilder: (_, child, progress) => progress == null
                  ? child
                  : Center(
                      child: SizedBox.square(
                        dimension: iconSize / 2,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: KioskTokens.imagePlaceholderIcon.withValues(
                            alpha: 0.4,
                          ),
                        ),
                      ),
                    ),
            ),
    );
  }
}

class _BagStepper extends StatelessWidget {
  const _BagStepper({
    required this.count,
    required this.canRemove,
    required this.onAdd,
    required this.onRemove,
    required this.decreaseLabel,
    required this.increaseLabel,
    this.fullWidth = false,
  });

  final int count;
  final bool canRemove;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final String decreaseLabel;
  final String increaseLabel;
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final countWidget = Text(
      '$count',
      style: theme.textTheme.displaySmall?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Directionality(
      // Keep [-] count [+] in a fixed visual order regardless of locale
      // direction; the numeric stepper reads more cleanly left-to-right.
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(999),
        ),
        padding: const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          children: [
            _StepperButton(
              icon: Icons.remove_rounded,
              onPressed: canRemove ? onRemove : null,
              tooltip: decreaseLabel,
            ),
            if (fullWidth)
              Expanded(child: Center(child: countWidget))
            else
              SizedBox(width: 96, child: Center(child: countWidget)),
            _StepperButton(
              icon: Icons.add_rounded,
              onPressed: onAdd,
              tooltip: increaseLabel,
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled ? scheme.primary : scheme.surfaceContainer,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 72,
            height: 72,
            child: Icon(
              icon,
              color: enabled
                  ? scheme.onPrimary
                  : scheme.onSurfaceVariant.withValues(alpha: 0.4),
              size: 36,
            ),
          ),
        ),
      ),
    );
  }
}
