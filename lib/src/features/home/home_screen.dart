import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/locale/locale_controller.dart';
import '../../core/network/connectivity_controller.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/logout_confirm_dialog.dart';
import '../../core/widgets/out_of_service_dialog.dart';
import '../../l10n/generated/app_localizations.dart';
import '../auth/data/auth_controller.dart';
import '../catalog/data/catalog_sync_controller.dart';
import '../catalog/domain/catalog_state.dart';
import '../device_info/data/device_info_service.dart';
import '../device_info/presentation/device_info_sheet.dart';
import '../member/presentation/member_lookup_dialog.dart';
import '../printer/data/printer_controller.dart';
import '../rfid/data/rfid_reader_controller.dart';
import '../rfid/domain/reader_status.dart';
import '../session/data/session_controller.dart';
import 'widgets/ad_card.dart';

Future<void> _startSession(BuildContext context, WidgetRef ref) async {
  // Gate the session on a ready reader: if it isn't connected (offline,
  // errored, disconnected, or still connecting) the kiosk can't scan, so tell
  // the shopper it's out of service and don't enter a dead session.
  final readerReady = ref.read(rfidReaderControllerProvider).status.isConnected;
  if (!readerReady) {
    await showOutOfServiceDialog(context);
    return;
  }
  // Reset before showing the modal so the member controller is in a clean
  // state for the new shopper.
  ref.read(sessionControllerProvider.notifier).reset();
  final outcome = await showMemberLookupDialog(context);
  if (!context.mounted) return;
  if (outcome == MemberLookupOutcome.cancelled) return;
  context.go(AppRoutes.session);
}

Future<void> _openKioskMenu(BuildContext context, WidgetRef ref) async {
  final scheme = Theme.of(context).colorScheme;
  final l10n = AppLocalizations.of(context);
  final action = await showModalBottomSheet<_MenuAction>(
    context: context,
    showDragHandle: true,
    backgroundColor: scheme.surfaceContainerHigh,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(KioskTokens.radiusLarge),
      ),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KioskTokens.spaceL,
          0,
          KioskTokens.spaceL,
          KioskTokens.spaceL,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KioskTokens.spaceS),
              child: Text(
                l10n.menuTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: KioskTokens.spaceS),
            ListTile(
              leading: Icon(Icons.category_rounded, color: scheme.primary),
              title: Text(l10n.menuCatalog),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () => Navigator.of(context).pop(_MenuAction.catalog),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(Icons.settings_rounded, color: scheme.primary),
              title: Text(l10n.menuReaderSettings),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () =>
                  Navigator.of(context).pop(_MenuAction.readerSettings),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(Icons.restore_rounded, color: scheme.primary),
              title: Text(l10n.menuRestoreTags),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () => Navigator.of(context).pop(_MenuAction.restoreTags),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(Icons.print_rounded, color: scheme.primary),
              title: Text(l10n.menuPrinterSettings),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () =>
                  Navigator.of(context).pop(_MenuAction.printerSettings),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(Icons.tune_rounded, color: scheme.primary),
              title: Text(l10n.menuPreferences),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () => Navigator.of(context).pop(_MenuAction.preferences),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(Icons.receipt_long_rounded, color: scheme.primary),
              title: Text(l10n.menuTransactions),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () => Navigator.of(context).pop(_MenuAction.transactions),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(
                Icons.developer_board_rounded,
                color: scheme.primary,
              ),
              title: Text(l10n.menuDeviceInfo),
              // The engine Flutter selected, at a glance.
              subtitle: Consumer(
                builder: (context, ref, _) {
                  final engine = ref
                      .watch(deviceInfoProvider)
                      .value
                      ?.selectedEngine;
                  return engine == null
                      ? const SizedBox.shrink()
                      : Text(l10n.graphicsEngineAutomatic(engine.displayName));
                },
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () => Navigator.of(context).pop(_MenuAction.deviceInfo),
            ),
            const SizedBox(height: KioskTokens.spaceXS),
            ListTile(
              leading: Icon(Icons.logout_rounded, color: scheme.error),
              title: Text(l10n.logout),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              ),
              onTap: () => Navigator.of(context).pop(_MenuAction.logout),
            ),
          ],
        ),
      ),
    ),
  );

  if (action == null || !context.mounted) return;
  switch (action) {
    case _MenuAction.catalog:
      context.push(AppRoutes.catalog);
    case _MenuAction.readerSettings:
      context.push(AppRoutes.readerSettings);
    case _MenuAction.restoreTags:
      context.push(AppRoutes.restoreTags);
    case _MenuAction.printerSettings:
      context.push(AppRoutes.printerSettings);
    case _MenuAction.preferences:
      context.push(AppRoutes.preferences);
    case _MenuAction.transactions:
      context.push(AppRoutes.transactions);
    case _MenuAction.deviceInfo:
      await showDeviceInfoSheet(context);
    case _MenuAction.logout:
      final confirmed = await showLogoutConfirmDialog(context);
      if (!confirmed || !context.mounted) return;
      ref.read(authControllerProvider.notifier).logout();
  }
}

enum _MenuAction {
  catalog,
  readerSettings,
  restoreTags,
  printerSettings,
  preferences,
  transactions,
  deviceInfo,
  logout,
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
                _TopBar(onOpenMenu: () => _openKioskMenu(context, ref)),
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

  final VoidCallback onOpenMenu;

  /// The hamburger is the only tappable control in the row, so it keeps a
  /// comfortable size while the staff-only status glyphs stay small.
  static const double _menuIconSize = 36;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final readerStatus = ref.watch(
      rfidReaderControllerProvider.select((s) => s.status),
    );
    final printerState = ref.watch(printerControllerProvider);
    final internetStatus = ref.watch(
      connectivityControllerProvider.select((s) => s.status),
    );
    final catalog = ref.watch(catalogSyncControllerProvider);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
          ),
          child: Icon(
            KioskTokens.brandIcon,
            color: scheme.onPrimaryContainer,
            size: 32,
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
            // printer). Kept deliberately small and grouped in a quiet pill so
            // they don't compete with customer-facing content; color carries
            // the state and the tooltip (long-press) carries the detail.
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
                ),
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
              ],
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Tooltip(
              message: l10n.menu,
              child: IconButton(
                onPressed: onOpenMenu,
                iconSize: _menuIconSize,
                icon: Icon(Icons.menu_rounded, color: scheme.onSurfaceVariant),
              ),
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

  // Always the product-catalog glyph (matches the menu's "Catalog" entry); the
  // sync state is conveyed by color + tooltip, not by swapping the icon.
  IconData _catalogIcon(CatalogState c) => Icons.category_rounded;

  Color _catalogColor(CatalogState c, ColorScheme scheme) {
    if (_catalogUninitialized(c)) return scheme.outline; // no status yet (gray)
    if (c.isSyncing || c.isCheckingForUpdates) return scheme.secondary;
    if (c.hasError || _catalogNeverSynced(c)) {
      return KioskTokens.statusOffline; // failed / not synced yet (red)
    }
    if (c.needsSync) return scheme.tertiary; // update available
    return KioskTokens.statusOnline; // ready
  }

  String _catalogTooltip(CatalogState c, AppLocalizations l10n) {
    if (_catalogUninitialized(c)) return l10n.catalogStatusInitializing;
    if (c.isSyncing || c.isCheckingForUpdates) return l10n.catalogStatusSyncing;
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
  });

  final IconData icon;
  final Color color;
  final String tooltip;

  static const double _size = 16;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Icon(icon, size: _size, color: color),
    );
  }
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
        final titleSize = (side * 0.16).clamp(32.0, 96.0);
        final subtitleSize = (side * 0.06).clamp(16.0, 38.0);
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
        height: KioskTokens.touchTargetHero,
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
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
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
            for (final (locale, code, name) in _options)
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
