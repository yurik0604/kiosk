import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/locale/locale_controller.dart';
import '../../core/network/connectivity_controller.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/out_of_service_dialog.dart';
import '../../l10n/generated/app_localizations.dart';
import '../catalog/data/catalog_sync_controller.dart';
import '../catalog/domain/catalog_state.dart';
import '../catalog/presentation/catalog_update_wait_dialog.dart';
import '../checkout/data/payment_terminal_status_provider.dart';
import '../kiosk/data/kiosk_controller.dart';
import '../kiosk/domain/kiosk_preferences.dart';
import '../member/presentation/member_lookup_dialog.dart';
import '../printer/data/printer_controller.dart';
import '../rfid/data/rfid_reader_controller.dart';
import '../rfid/domain/reader_status.dart';
import '../session/data/session_controller.dart';
import 'widgets/ad_card.dart';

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
  // before the shopper starts (and again after the member step, in case one
  // started meanwhile — the kiosk counts as idle while the modal is open).
  await waitForCatalogUpdate(context, ref);
  if (!context.mounted) return;
  // Reset before showing the modal so the member controller is in a clean
  // state for the new shopper.
  ref.read(sessionControllerProvider.notifier).reset();
  final outcome = await showMemberLookupDialog(context);
  if (!context.mounted) return;
  if (outcome == MemberLookupOutcome.cancelled) return;
  await waitForCatalogUpdate(context, ref);
  if (!context.mounted) return;
  context.go(AppRoutes.session);
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceL),
            child: Column(
              children: [
                _TopBar(onOpenMenu: () => context.push(AppRoutes.menu)),
                const SizedBox(height: KioskTokens.spaceL),
                const Expanded(flex: 2, child: _Hero()),
                const SizedBox(height: KioskTokens.spaceL),
                const Expanded(flex: 1, child: _AdCarousel()),
                const SizedBox(height: KioskTokens.spaceL),
                _StartSessionButton(
                  label: l10n.clickToStart,
                  onTap: () => _startSession(context, ref),
                  color: scheme.primary,
                ),
                const SizedBox(height: KioskTokens.spaceL),
                const SizedBox(height: 64, child: _LanguageSwitcher()),
              ],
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
    final scheme = Theme.of(context).colorScheme;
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
        // The store icon opens the staff menu. A Material + InkWell, so the
        // tap shows a ripple on the tile's own color.
        Tooltip(
          message: l10n.menu,
          child: Semantics(
            button: true,
            label: l10n.menu,
            child: Material(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onOpenMenu,
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: Icon(
                    KioskTokens.brandIcon,
                    color: scheme.onPrimaryContainer,
                    size: 32,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.appName.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.headlineMedium?.copyWith(fontSize: 26),
              ),
              Text(
                l10n.topBarSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: scheme.secondary,
                  fontSize: 11,
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: KioskTokens.spaceS),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Staff-only health indicators (internet / catalog / reader /
            // printer / payment terminal). Kept deliberately small and grouped
            // in a quiet pill so they don't compete with customer-facing
            // content; color carries the state and the tooltip (long-press)
            // carries the detail.
            _StatusCluster(
              items: [
                _StatusGlyph(
                  icon: internetStatus.isOnline
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  color: _internetColor(internetStatus, scheme),
                  tooltip: internetStatus.isOnline ? l10n.online : l10n.offline,
                ),
                // ALWAYS shown: gray until a group/catalog is initialized.
                _StatusGlyph(
                  icon: _catalogIcon(catalog),
                  color: _catalogColor(catalog, scheme),
                  tooltip: _catalogTooltip(catalog, l10n),
                  spinning: _catalogBusy(catalog),
                ),
                if (usesReader)
                  _StatusGlyph(
                    icon: Icons.sensors_rounded,
                    color: _statusColor(readerStatus, scheme),
                    tooltip: readerStatus.isConnected
                        ? l10n.online
                        : l10n.offline,
                  ),
                // Reflects lifecycle + last hardware snapshot (paper / cover /
                // error), so a jam or empty roll shows red here too.
                _StatusGlyph(
                  icon: Icons.print_rounded,
                  color: _printerColor(printerState, scheme),
                  tooltip: _printerTooltip(printerState, l10n),
                ),
                // Payment setup + whether the terminal answers (re-checked
                // while home is shown), so an unpaired or switched-off
                // terminal shows before a shopper reaches the checkout.
                _StatusGlyph(
                  icon: _terminalIcon(terminal),
                  color: _terminalColor(terminal, scheme),
                  tooltip: _terminalTooltip(terminal, l10n),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Color _statusColor(ReaderStatus s, ColorScheme scheme) {
    switch (s) {
      case ReaderStatus.reading:
      case ReaderStatus.connected:
      case ReaderStatus.idle:
        return KioskTokens.statusOnline;
      case ReaderStatus.connecting:
        return scheme.secondary;
      case ReaderStatus.error:
      case ReaderStatus.offline:
      case ReaderStatus.disconnected:
        // Not connected is a real problem for a kiosk that can't scan, so flag
        // it red rather than a passive gray.
        return KioskTokens.statusOffline;
    }
  }

  IconData _terminalIcon(PaymentTerminalStatus s) => switch (s) {
    PaymentTerminalStatus.loading ||
    PaymentTerminalStatus.checking ||
    PaymentTerminalStatus.online => Icons.credit_card_rounded,
    PaymentTerminalStatus.off ||
    PaymentTerminalStatus.notSetUp ||
    PaymentTerminalStatus.unsupported ||
    PaymentTerminalStatus.offline => Icons.credit_card_off_rounded,
  };

  Color _terminalColor(PaymentTerminalStatus s, ColorScheme scheme) =>
      switch (s) {
        PaymentTerminalStatus.online => KioskTokens.statusOnline,
        PaymentTerminalStatus.checking => scheme.secondary,
        // Not loaded yet, or card payment deliberately off (gray).
        PaymentTerminalStatus.loading ||
        PaymentTerminalStatus.off => scheme.outline,
        PaymentTerminalStatus.notSetUp ||
        PaymentTerminalStatus.unsupported ||
        PaymentTerminalStatus.offline => KioskTokens.statusOffline,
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

  Color _internetColor(ConnectivityStatus s, ColorScheme scheme) {
    switch (s) {
      case ConnectivityStatus.online:
        return KioskTokens.statusOnline;
      case ConnectivityStatus.offline:
        return KioskTokens.statusOffline;
      case ConnectivityStatus.unknown:
        return scheme.outline;
    }
  }

  /// True when the last hardware snapshot reports a blocking condition (out of
  /// paper, cover open, offline, mechanical error). A healthy or never-queried
  /// snapshot doesn't trip this.
  bool _printerHardwareBlocked(PrinterState s) =>
      s.hardware?.blocksPrinting ?? false;

  Color _printerColor(PrinterState s, ColorScheme scheme) {
    // Hardware trouble (jam / empty roll / open cover) overrides an otherwise
    // "ready" lifecycle status.
    if (_printerHardwareBlocked(s)) return KioskTokens.statusOffline;
    switch (s.status) {
      case PrinterStatus.ready:
        return KioskTokens.statusOnline;
      case PrinterStatus.printing:
        return scheme.secondary;
      case PrinterStatus.error:
        return KioskTokens.statusOffline;
      case PrinterStatus.unconfigured:
        return scheme.outline; // no printer set up yet (gray)
    }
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

  Color _catalogColor(CatalogState c, ColorScheme scheme) {
    if (_catalogUninitialized(c)) return scheme.outline; // no status yet (gray)
    if (_catalogBusy(c)) return scheme.secondary;
    if (c.hasError || _catalogNeverSynced(c)) {
      return KioskTokens.statusOffline; // failed / not synced yet (red)
    }
    if (c.needsSync) return scheme.tertiary; // update available
    return KioskTokens.statusOnline; // ready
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

/// Compact, low-contrast container for the staff-only status glyphs.
class _StatusCluster extends StatelessWidget {
  const _StatusCluster({required this.items});

  final List<_StatusGlyph> items;

  static const double _gap = 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(KioskTokens.radiusSmall),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: items,
        ),
      ),
    );
  }
}

/// A single small, color-coded status icon with a tooltip for staff.
class _StatusGlyph extends StatelessWidget {
  const _StatusGlyph({
    required this.icon,
    required this.color,
    required this.tooltip,
    this.spinning = false,
  });

  final IconData icon;
  final Color color;
  final String tooltip;

  /// Rotates the icon clockwise, for work in progress.
  final bool spinning;

  static const double _size = 16;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon, size: _size, color: color);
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

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Scale the hero typography to the card so it never overflows on
        // small (mobile) screens while keeping its impact on large kiosks.
        final side = constraints.biggest.shortestSide;
        final titleSize = (side * 0.12).clamp(32.0, 72.0);
        final subtitleSize = (side * 0.045).clamp(16.0, 28.0);
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [scheme.primary, scheme.secondary],
            ),
            borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
          ),
          child: Stack(
            children: [
              PositionedDirectional(
                end: -40,
                bottom: -40,
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              PositionedDirectional(
                end: 60,
                top: -60,
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(KioskTokens.spaceL),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KioskTokens.spaceS,
                        vertical: KioskTokens.spaceXS,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(
                          KioskTokens.radiusSmall,
                        ),
                      ),
                      child: Text(
                        l10n.heroEyebrow,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                          fontSize: 13,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                l10n.heroTitle,
                                style: Theme.of(context).textTheme.displayLarge
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontSize: titleSize,
                                      fontWeight: FontWeight.w800,
                                      height: 1.05,
                                    ),
                              ),
                            ),
                          ),
                          const SizedBox(height: KioskTokens.spaceS),
                          Text(
                            l10n.heroSubtitle,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontWeight: FontWeight.w400,
                                  fontSize: subtitleSize,
                                  height: 1.35,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StartSessionButton extends StatefulWidget {
  const _StartSessionButton({
    required this.onTap,
    required this.color,
    required this.label,
  });

  final VoidCallback onTap;
  final Color color;
  final String label;

  @override
  State<_StartSessionButton> createState() => _StartSessionButtonState();
}

class _StartSessionButtonState extends State<_StartSessionButton>
    with SingleTickerProviderStateMixin {
  /// The button's height as a share of the screen's shortest side (96 on an
  /// 800-wide tablet), within a comfortable range for any kiosk screen.
  static const double _heightShare = 0.12;
  static const double _minHeight = 80;
  static const double _maxHeight = 128;

  /// The label's size as a share of the button's height, so the text keeps
  /// the same weight inside the button on every screen (a long translation
  /// still shrinks to fit the width).
  static const double _labelShare = 0.36;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).shortestSide * _heightShare)
        .clamp(_minHeight, _maxHeight);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final glow = 0.25 + 0.15 * _pulse.value;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KioskTokens.radiusXLarge),
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: glow),
                blurRadius: 32,
                spreadRadius: 2,
              ),
            ],
          ),
          child: child,
        );
      },
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: FilledButton(
          onPressed: widget.onTap,
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(KioskTokens.radiusXLarge),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 32),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              widget.label.toUpperCase(),
              maxLines: 1,
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                color: Theme.of(context).colorScheme.onPrimary,
                fontSize: height * _labelShare,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
                height: 1.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AdCarousel extends StatefulWidget {
  const _AdCarousel();

  @override
  State<_AdCarousel> createState() => _AdCarouselState();
}

class _AdCarouselState extends State<_AdCarousel> {
  final _controller = PageController();
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_controller.hasClients) return;
      _index = (_index + 1) % 3;
      _controller.animateToPage(
        _index,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ads = <AdItem>[
      AdItem(
        title: l10n.adFw26Title,
        subtitle: l10n.adFw26Subtitle,
        icon: Icons.local_offer_outlined,
        imageUrl:
            'https://images.unsplash.com/photo-1483985988355-763728e1935b?w=1200&q=80',
      ),
      AdItem(
        title: l10n.adAlterationsTitle,
        subtitle: l10n.adAlterationsSubtitle,
        icon: Icons.content_cut_rounded,
        imageUrl:
            'https://images.unsplash.com/photo-1556905055-8f358a7a47b2?w=1200&q=80',
      ),
      AdItem(
        title: l10n.adSpringTitle,
        subtitle: l10n.adSpringSubtitle,
        icon: Icons.auto_awesome_outlined,
        imageUrl:
            'https://images.unsplash.com/photo-1490481651871-ab68de25d43d?w=1200&q=80',
      ),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
      child: PageView.builder(
        controller: _controller,
        itemCount: ads.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: AdCard(ad: ads[i]),
        ),
      ),
    );
  }
}

class _LanguageSwitcher extends ConsumerWidget {
  const _LanguageSwitcher();

  static const _options = [
    (Locale('en'), 'EN', 'English'),
    (Locale('he'), 'עב', 'עברית'),
    (Locale('ar'), 'ع', 'العربية'),
    (Locale('ru'), 'RU', 'Русский'),
  ];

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
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (locale, code, name) in options)
              _LangChip(
                label: code,
                tooltip: name,
                selected: current.languageCode == locale.languageCode,
                onTap: () => ref
                    .read(localeControllerProvider.notifier)
                    .setLocale(locale),
              ),
          ],
        ),
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: AnimatedContainer(
        duration: KioskTokens.motionFast,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KioskTokens.spaceM,
                vertical: 12,
              ),
              constraints: const BoxConstraints(minWidth: 56),
              alignment: Alignment.center,
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
