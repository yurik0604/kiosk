import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kiosk/src/core/router/app_router.dart';
import 'package:kiosk/src/core/router/kiosk_idle_provider.dart';

void main() {
  testWidgets('follows the router without changing state during a build', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: [
        GoRoute(path: AppRoutes.home, builder: (_, _) => const Text('home')),
        GoRoute(path: AppRoutes.checkout, builder: (_, _) => const Text('pay')),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [appRouterProvider.overrideWithValue(router)],
    );
    addTearDown(container.dispose);
    // Listened before the first frame, as at boot (catalog auto-sync).
    container.listen(kioskIdleProvider, (_, _) {});

    // The router reports its first route while the tree builds: this threw
    // "Tried to modify a provider while the widget tree was building".
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(container.read(kioskIdleProvider), isTrue);

    router.go(AppRoutes.checkout);
    await tester.pumpAndSettle();
    expect(container.read(currentRoutePathProvider), AppRoutes.checkout);
    expect(container.read(kioskIdleProvider), isFalse);

    router.go(AppRoutes.home);
    await tester.pumpAndSettle();
    expect(container.read(kioskIdleProvider), isTrue);
  });
}
