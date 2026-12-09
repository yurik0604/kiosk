import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_router.dart';

/// The path of the screen the router currently shows (e.g. `/home`).
final currentRoutePathProvider = NotifierProvider<CurrentRoutePath, String>(
  CurrentRoutePath.new,
);

class CurrentRoutePath extends Notifier<String> {
  @override
  String build() {
    final delegate = ref.watch(appRouterProvider).routerDelegate;
    // The router notifies while the widget tree is building (its first route
    // at startup, redirects), when a provider must not change. The new path is
    // published right after, reading the latest one then — so a burst of
    // notifications (a redirect chain) ends in the final screen.
    var scheduled = false;
    void update() {
      if (scheduled) return;
      scheduled = true;
      scheduleMicrotask(() {
        scheduled = false;
        if (ref.mounted) state = delegate.currentConfiguration.uri.path;
      });
    }

    delegate.addListener(update);
    ref.onDispose(() => delegate.removeListener(update));
    return delegate.currentConfiguration.uri.path;
  }
}

/// Whether the kiosk is idle: on the home (welcome) screen, with no shopper in
/// a session, checkout or staff in an admin screen. Disruptive background work
/// (e.g. a catalog re-import, which empties the catalog before refilling it)
/// waits for this.
final kioskIdleProvider = Provider<bool>(
  (ref) => ref.watch(currentRoutePathProvider) == AppRoutes.home,
);
