import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kiosk/src/core/locale/locale_controller.dart';
import 'package:kiosk/src/core/locale/shopper_language_reset.dart';
import 'package:kiosk/src/core/router/app_router.dart';

void main() {
  group('LocaleController', () {
    late ProviderContainer container;
    LocaleController controller() =>
        container.read(localeControllerProvider.notifier);
    Locale locale() => container.read(localeControllerProvider);

    setUp(() => container = ProviderContainer());
    tearDown(() => container.dispose());

    test("a shopper's pick returns to the kiosk default on reset", () {
      controller().applyDefaultLanguage('he');
      expect(locale(), const Locale('he'));

      controller().setLocale(const Locale('ru'));
      expect(locale(), const Locale('ru'));
      expect(controller().defaultLocale, const Locale('he'));

      controller().resetToDefault();
      expect(locale(), const Locale('he'));
    });

    test('an unknown default language is ignored', () {
      controller().applyDefaultLanguage('he');
      controller().applyDefaultLanguage('xx');
      expect(locale(), const Locale('he'));
      expect(controller().defaultLocale, const Locale('he'));
    });
  });

  testWidgets('leaving a visit for home returns to the default language', (
    tester,
  ) async {
    GoRoute route(String path) =>
        GoRoute(path: path, builder: (_, _) => Text(path));
    final router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: [
        route(AppRoutes.home),
        route(AppRoutes.session),
        route(AppRoutes.checkout),
        route(AppRoutes.menu),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [appRouterProvider.overrideWithValue(router)],
    );
    addTearDown(container.dispose);
    container.read(shopperLanguageResetProvider);
    final locales = container.read(localeControllerProvider.notifier)
      ..applyDefaultLanguage('he');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> go(String path) async {
      router.go(path);
      await tester.pumpAndSettle();
    }

    // Picked on home, kept through the visit, reset when it ends.
    locales.setLocale(const Locale('ru'));
    await go(AppRoutes.session);
    await go(AppRoutes.checkout);
    expect(container.read(localeControllerProvider), const Locale('ru'));
    await go(AppRoutes.home);
    expect(container.read(localeControllerProvider), const Locale('he'));

    // Staff screens are not a visit: back home keeps the language.
    locales.setLocale(const Locale('ar'));
    await go(AppRoutes.menu);
    await go(AppRoutes.home);
    expect(container.read(localeControllerProvider), const Locale('ar'));
  });
}
