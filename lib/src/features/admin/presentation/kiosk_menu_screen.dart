import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/logout_confirm_dialog.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auth/data/auth_controller.dart';
import '../../auth/domain/auth_user.dart';
import '../../device_info/presentation/device_info_sheet.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../kiosk/domain/kiosk.dart';
import '../../kiosk/domain/kiosk_location.dart';
import '../../../core/widgets/button_label.dart';

/// The staff menu, full screen, under the staff screens' header: a hero card
/// naming this kiosk (its name as the big title, the location under it, then
/// group / id / signed-in user), followed by every menu destination as a large
/// touch tile and sign-out.
class KioskMenuScreen extends ConsumerWidget {
  const KioskMenuScreen({super.key});

  /// Wide enough for content on a landscape kiosk without the tiles turning
  /// into long, sparse strips.
  static const double _maxContentWidth = 1040;

  /// At or above this content width the tile grid uses three columns.
  static const double _threeColumnBreakpoint = 860;

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showLogoutConfirmDialog(context);
    if (!confirmed || !context.mounted) return;
    // The router's auth redirect takes the kiosk to login.
    ref.read(authControllerProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final kiosk = ref.watch(kioskControllerProvider.select((s) => s.kiosk));
    final user = ref.watch(authControllerProvider.select((s) => s.user));

    final operations = [
      _MenuItem(
        icon: Icons.category_rounded,
        title: l10n.menuCatalog,
        hint: l10n.menuCatalogHint,
        onTap: () => context.push(AppRoutes.catalog),
      ),
      _MenuItem(
        icon: Icons.receipt_long_rounded,
        title: l10n.menuTransactions,
        hint: l10n.menuTransactionsHint,
        onTap: () => context.push(AppRoutes.transactions),
      ),
      _MenuItem(
        icon: Icons.restore_rounded,
        title: l10n.menuRestoreTags,
        hint: l10n.menuRestoreTagsHint,
        onTap: () => context.push(AppRoutes.restoreTags),
      ),
      _MenuItem(
        icon: Icons.block_rounded,
        title: l10n.menuDeactivateTags,
        hint: l10n.menuDeactivateTagsHint,
        onTap: () => context.push(AppRoutes.deactivateTags),
      ),
    ];
    final setup = [
      _MenuItem(
        icon: Icons.sensors_rounded,
        title: l10n.menuReaderSettings,
        hint: l10n.menuReaderSettingsHint,
        onTap: () => context.push(AppRoutes.readerSettings),
      ),
      _MenuItem(
        icon: Icons.print_rounded,
        title: l10n.menuPrinterSettings,
        hint: l10n.menuPrinterSettingsHint,
        onTap: () => context.push(AppRoutes.printerSettings),
      ),
      _MenuItem(
        icon: Icons.point_of_sale_rounded,
        title: l10n.menuPaymentTerminal,
        hint: l10n.menuPaymentTerminalHint,
        onTap: () => context.push(AppRoutes.paymentTerminalSettings),
      ),
      _MenuItem(
        icon: Icons.tune_rounded,
        title: l10n.menuPreferences,
        hint: l10n.menuPreferencesHint,
        onTap: () => context.push(AppRoutes.preferences),
      ),
      _MenuItem(
        icon: Icons.developer_board_rounded,
        title: l10n.menuDeviceInfo,
        hint: l10n.menuDeviceInfoHint,
        onTap: () => showDeviceInfoSheet(context),
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const _Header(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KioskTokens.spaceL,
                  0,
                  KioskTokens.spaceL,
                  KioskTokens.spaceXL,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _maxContentWidth,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final columns =
                            constraints.maxWidth >= _threeColumnBreakpoint
                            ? 3
                            : 2;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _KioskHero(kiosk: kiosk, user: user),
                            const SizedBox(height: KioskTokens.spaceXL),
                            _SectionLabel(label: l10n.menuSectionOperations),
                            const SizedBox(height: KioskTokens.spaceS),
                            _TileGrid(items: operations, columns: columns),
                            const SizedBox(height: KioskTokens.spaceXL),
                            _SectionLabel(label: l10n.menuSectionSetup),
                            const SizedBox(height: KioskTokens.spaceS),
                            _TileGrid(items: setup, columns: columns),
                            const SizedBox(height: KioskTokens.spaceXL),
                            _LogoutButton(
                              onPressed: () => _logout(context, ref),
                            ),
                          ],
                        );
                      },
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

/// The kiosk's screen header, as the other staff screens': a large back
/// button and the menu's title.
class _Header extends StatelessWidget {
  const _Header();

  static const double _appBarHeight = 96;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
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
          children: [
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.arrow_back_rounded),
              color: scheme.onSurfaceVariant,
              tooltip: l10n.menuClose,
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
                l10n.menuTitle,
                style: titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The kiosk's identity: the kiosk name as the big title, its location and
/// description, then the group / id / signed-in user panel.
class _KioskHero extends StatelessWidget {
  const _KioskHero({required this.kiosk, required this.user});

  final Kiosk? kiosk;
  final AuthUser? user;

  static String _locationText(KioskLocation? location, AppLocalizations l10n) {
    if (location == null) return l10n.menuNoLocation;
    final name = location.name.trim();
    final label = location.label.trim();
    if (label.isEmpty || label == name) return name;
    if (name.isEmpty) return label;
    return '$name · $label';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final kiosk = this.kiosk;
    final name = kiosk?.name.trim() ?? '';
    final description = kiosk?.description.trim() ?? '';
    final onHero = scheme.onPrimaryContainer;

    return Container(
      padding: const EdgeInsets.all(KioskTokens.spaceL),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            scheme.primaryContainer,
            Color.alphaBlend(
              scheme.primary.withValues(alpha: 0.18),
              scheme.primaryContainer,
            ),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
                ),
                child: Icon(
                  KioskTokens.brandIcon,
                  size: 40,
                  color: scheme.onPrimary,
                ),
              ),
              const SizedBox(width: KioskTokens.spaceM),
              Expanded(
                child: Text(
                  name.isEmpty ? l10n.appName : name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.displayMedium?.copyWith(
                    color: onHero,
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: KioskTokens.spaceM),
          Row(
            children: [
              Icon(Icons.place_rounded, size: 28, color: onHero),
              const SizedBox(width: KioskTokens.spaceXS),
              Expanded(
                child: Text(
                  _locationText(kiosk?.location, l10n),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: onHero,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: KioskTokens.spaceXS),
            Text(
              description,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: onHero.withValues(alpha: 0.8),
              ),
            ),
          ],
          const SizedBox(height: KioskTokens.spaceM),
          _IdentityPanel(kiosk: kiosk, user: user),
        ],
      ),
    );
  }
}

/// The hero's subcard: group, kiosk id and signed-in user as three equal
/// segments on one panel — side by side when there's room, stacked otherwise.
class _IdentityPanel extends StatelessWidget {
  const _IdentityPanel({required this.kiosk, required this.user});

  final Kiosk? kiosk;
  final AuthUser? user;

  /// Below this width the three segments stack instead of sitting in a row.
  static const double _rowBreakpoint = 640;

  static String? _distinct(String detail, String value) {
    final trimmed = detail.trim();
    return trimmed.isEmpty || trimmed == value.trim() ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final kiosk = this.kiosk;
    final group = kiosk?.group;
    final user = this.user;
    final hasGroup = group != null && group.name.trim().isNotEmpty;

    final segments = <Widget>[
      _IdentitySegment(
        leading: const _SegmentIcon(icon: Icons.groups_rounded),
        label: l10n.menuKioskGroup,
        value: hasGroup ? group.name.trim() : l10n.menuNotAssigned,
        detail: hasGroup ? _distinct(group.slug, group.name) : null,
        muted: !hasGroup,
      ),
      if (kiosk != null)
        _IdentitySegment(
          leading: const _SegmentIcon(icon: Icons.tag_rounded),
          label: l10n.menuKioskId,
          value: '#${kiosk.id}',
          detail: _distinct(kiosk.slug, kiosk.name),
          ltr: true,
        ),
      if (user != null && user.displayName.trim().isNotEmpty)
        _IdentitySegment(
          leading: _UserAvatar(name: user.displayName),
          label: l10n.menuSignedInAs,
          value: user.displayName.trim(),
          detail: _distinct(user.username, user.displayName),
          detailLtr: true,
        ),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final divider = scheme.outlineVariant.withValues(alpha: 0.7);
          if (constraints.maxWidth >= _rowBreakpoint) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < segments.length; i++) ...[
                    if (i > 0)
                      VerticalDivider(
                        width: 1,
                        thickness: 1,
                        indent: KioskTokens.spaceS,
                        endIndent: KioskTokens.spaceS,
                        color: divider,
                      ),
                    Expanded(child: segments[i]),
                  ],
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < segments.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: KioskTokens.spaceS,
                    endIndent: KioskTokens.spaceS,
                    color: divider,
                  ),
                segments[i],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// One identity fact: a leading badge, a small-caps label, the value, and an
/// optional secondary detail (slug / username) under it.
class _IdentitySegment extends StatelessWidget {
  const _IdentitySegment({
    required this.leading,
    required this.label,
    required this.value,
    this.detail,
    this.ltr = false,
    this.detailLtr = false,
    this.muted = false,
  });

  final Widget leading;
  final String label;
  final String value;
  final String? detail;

  /// Codes and ids stay left-to-right so an RTL UI can't reorder them.
  final bool ltr;
  final bool detailLtr;

  /// De-emphasise placeholder values such as "Not assigned".
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = this.detail;
    return Padding(
      padding: const EdgeInsets.all(KioskTokens.spaceS),
      child: Row(
        children: [
          leading,
          const SizedBox(width: KioskTokens.spaceS),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: ltr ? TextDirection.ltr : null,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: muted ? scheme.onSurfaceVariant : scheme.onSurface,
                    fontWeight: FontWeight.w700,
                    fontStyle: muted ? FontStyle.italic : null,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: ltr || detailLtr ? TextDirection.ltr : null,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentIcon extends StatelessWidget {
  const _SegmentIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(KioskTokens.radiusSmall + 4),
      ),
      child: Icon(icon, size: 28, color: scheme.onPrimaryContainer),
    );
  }
}

/// The signed-in user's initials in a solid circle, so the user segment
/// reads as a person rather than another fact.
class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.name});

  final String name;

  static String initials(String name) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return CircleAvatar(
      radius: 26,
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      child: Text(
        initials(name),
        style: theme.textTheme.titleMedium?.copyWith(
          color: scheme.onPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        letterSpacing: 2,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.secondary,
      ),
    );
  }
}

class _MenuItem {
  const _MenuItem({
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;
}

/// Equal-width tiles, [columns] per row; rows size to their content so long
/// translations wrap instead of clipping (a fixed-aspect grid would clip).
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.items, required this.columns});

  final List<_MenuItem> items;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var start = 0; start < items.length; start += columns) {
      if (start > 0) rows.add(const SizedBox(height: KioskTokens.spaceS));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < columns; i++) ...[
                if (i > 0) const SizedBox(width: KioskTokens.spaceS),
                Expanded(
                  child: start + i < items.length
                      ? _MenuTile(item: items[start + i])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item});

  final _MenuItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 160),
          child: Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceM),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(
                      KioskTokens.radiusSmall + 4,
                    ),
                  ),
                  child: Icon(
                    item.icon,
                    size: 32,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceS),
                Text(
                  item.title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.hint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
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

class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.logout_rounded, size: 28),
      label: ButtonLabel(l10n.logout),
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.error,
        side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
        minimumSize: const Size.fromHeight(KioskTokens.touchTargetSmall + 8),
        textStyle: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        ),
      ),
    );
  }
}
