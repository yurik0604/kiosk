import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/config/app_config.dart';
import 'package:kiosk/src/core/theme/accent_color.dart';
import 'package:kiosk/src/core/theme/app_theme.dart';
import 'package:kiosk/src/core/theme/appearance_controller.dart';
import 'package:kiosk/src/features/auth/data/secure_storage.dart';
import 'package:kiosk/src/features/preferences/presentation/accent_color_picker.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

/// In-memory stand-in for the device's secure storage.
class _MemoryStorage extends SecureStorage {
  _MemoryStorage([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

ProviderContainer _container(_MemoryStorage storage) {
  final container = ProviderContainer(
    overrides: [appearanceStorageProvider.overrideWithValue(storage)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('AccentColor.fromName', () {
    test('reads stored names; anything else is blue', () {
      expect(AccentColor.fromName('black'), AccentColor.black);
      expect(AccentColor.fromName('blue'), AccentColor.blue);
      expect(AccentColor.fromName(null), AccentColor.blue);
      expect(AccentColor.fromName('purple'), AccentColor.blue);
    });
  });

  group('AppTheme.colorScheme', () {
    test('black is a true black primary with white text on it', () {
      final scheme = AppTheme.colorScheme(Brightness.light, AccentColor.black);
      expect(scheme.primary, const Color(0xFF000000));
      expect(scheme.onPrimary, const Color(0xFFFFFFFF));
    });

    test('blue keeps the original look', () {
      final scheme = AppTheme.colorScheme(Brightness.light, AccentColor.blue);
      expect(scheme.primary, const Color(0xFF495D92));
      expect(scheme.onPrimary, const Color(0xFFFFFFFF));
    });

    test("each picker swatch is the primary its scheme really gets", () {
      for (final accent in AccentColor.values) {
        expect(
          AppTheme.colorScheme(Brightness.light, accent).primary,
          accent.swatch,
          reason: accent.name,
        );
      }
    });

    test('the gold secondary is the same for every color', () {
      final secondaries = AccentColor.values
          .map((a) => AppTheme.colorScheme(Brightness.light, a).secondary)
          .toSet();
      expect(secondaries, hasLength(1));
    });
  });

  group('AppearanceController', () {
    test('starts blue and loads the stored choice', () async {
      final storage = _MemoryStorage({
        AppConfig.appearanceAccentStorageKey: 'black',
      });
      final container = _container(storage);
      expect(container.read(appearanceControllerProvider), AccentColor.blue);

      await container.read(appearanceControllerProvider.notifier).load();
      expect(container.read(appearanceControllerProvider), AccentColor.black);
    });

    test('keeps blue when nothing is stored', () async {
      final container = _container(_MemoryStorage());
      await container.read(appearanceControllerProvider.notifier).load();
      expect(container.read(appearanceControllerProvider), AccentColor.blue);
    });

    test('a change applies at once and is stored for the next start', () async {
      final storage = _MemoryStorage();
      final container = _container(storage);

      await container
          .read(appearanceControllerProvider.notifier)
          .setAccent(AccentColor.black);

      expect(container.read(appearanceControllerProvider), AccentColor.black);
      expect(storage.values[AppConfig.appearanceAccentStorageKey], 'black');
    });
  });

  testWidgets('the color picker marks the current color and switches it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = _MemoryStorage();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appearanceStorageProvider.overrideWithValue(storage)],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AccentColorPicker()),
        ),
      ),
    );

    void expectSelected(String name, {required bool selected}) => expect(
      tester.getSemantics(find.bySemanticsLabel(name)),
      isSemantics(isSelected: selected),
      reason: name,
    );

    expectSelected('Blue', selected: true);
    expectSelected('Black', selected: false);

    await tester.tap(find.text('Black'));
    await tester.pumpAndSettle();

    expectSelected('Black', selected: true);
    expectSelected('Blue', selected: false);
    expect(storage.values[AppConfig.appearanceAccentStorageKey], 'black');
  });
}
