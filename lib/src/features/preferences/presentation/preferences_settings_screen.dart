import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/locale/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../kiosk/data/kiosk_controller.dart';
import 'accent_color_picker.dart';

/// Kiosk preferences screen — mirrors the reader/printer settings screens.
///
/// The main preference is the UI language; the Appearance section sets the
/// app's primary color (kept on this device). The kiosk's server default
/// (`preferences.default_language`) is applied on every restart; a change made
/// here overrides it only for the running session and resets to the server
/// default on the next restart (same semantics as the printer screen's
/// "applies for this session").
class PreferencesSettingsScreen extends ConsumerWidget {
  const PreferencesSettingsScreen({super.key});

  static const _languages = <(Locale, String Function(AppLocalizations))>[
    (Locale('en'), _englishName),
    (Locale('he'), _hebrewName),
    (Locale('ar'), _arabicName),
    (Locale('ru'), _russianName),
  ];

  static String _englishName(AppLocalizations l) => l.preferencesLanguageEnglish;
  static String _hebrewName(AppLocalizations l) => l.preferencesLanguageHebrew;
  static String _arabicName(AppLocalizations l) => l.preferencesLanguageArabic;
  static String _russianName(AppLocalizations l) => l.preferencesLanguageRussian;

  void _apply(BuildContext context, WidgetRef ref, Locale locale) {
    // Staff's choice becomes the kiosk's language (until the next restart
    // re-applies the server's), so the end of a visit returns to it.
    ref
        .read(localeControllerProvider.notifier)
        .applyDefaultLanguage(locale.languageCode);
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.preferencesApplied)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(localeControllerProvider);
    final serverDefault = ref.watch(
      kioskControllerProvider.select(
        (s) => s.kiosk?.preferences.effectiveDefaultLanguage,
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(title: l10n.preferencesTitle),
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
                        _SectionLabel(label: l10n.preferencesLanguageSection),
                        const SizedBox(height: KioskTokens.spaceS),
                        Text(
                          l10n.preferencesDefaultLanguageHelp,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color:
                                    Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: KioskTokens.spaceM),
                        _LanguageCard(
                          languages: _languages,
                          current: current,
                          serverDefault: serverDefault,
                          onSelected: (locale) => _apply(context, ref, locale),
                        ),
                        const SizedBox(height: KioskTokens.spaceXL),
                        _SectionLabel(label: l10n.preferencesAppearanceSection),
                        const SizedBox(height: KioskTokens.spaceS),
                        Text(
                          l10n.appearancePrimaryColorHelp,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color:
                                    Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: KioskTokens.spaceM),
                        const AccentColorPicker(),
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

/// A single inline row of radio-style language selectors — all languages side
/// by side, one per column. The active session language is highlighted; the
/// kiosk's server default is marked so operators know which comes back after a
/// restart.
class _LanguageCard extends StatelessWidget {
  const _LanguageCard({
    required this.languages,
    required this.current,
    required this.serverDefault,
    required this.onSelected,
  });

  final List<(Locale, String Function(AppLocalizations))> languages;
  final Locale current;
  final String? serverDefault;
  final ValueChanged<Locale> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Pin the toggle to LTR so the language order stays fixed and items never
    // reorder when the selection or app locale changes (mirrors the home-screen
    // language switcher).
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          for (var i = 0; i < languages.length; i++) ...[
            if (i > 0) const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: _LanguageOption(
                name: languages[i].$2(l10n),
                selected:
                    current.languageCode == languages[i].$1.languageCode,
                isDefault: serverDefault == languages[i].$1.languageCode,
                onTap: () => onSelected(languages[i].$1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One selectable language cell in the inline row: the cell itself is the
/// toggle — boxed and highlighted when active — with a small "default" marker
/// for the kiosk's server default.
class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.name,
    required this.selected,
    required this.isDefault,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final bool isDefault;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: KioskTokens.spaceM,
            horizontal: KioskTokens.spaceS,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                      color: selected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurface,
                    ),
              ),
              const SizedBox(height: 4),
              // Reserve the marker's height on every cell so all columns align,
              // showing the label only on the server default.
              SizedBox(
                height: 16,
                child: isDefault
                    ? Text(
                        l10n.preferencesDefaultLanguage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.secondary,
                              fontWeight: FontWeight.w600,
                            ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kiosk-style header matching the reader/printer settings screens: back button
/// + title.
class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  static const double _appBarHeight = 96;

  @override
  Widget build(BuildContext context) {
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
            letterSpacing: 2,
            color: Theme.of(context).colorScheme.secondary,
          ),
    );
  }
}
