import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../router/app_router.dart';
import '../router/kiosk_idle_provider.dart';
import 'locale_controller.dart';

/// The screens of a shopper's visit: leaving them for home ends the visit.
const _visitRoutes = {AppRoutes.session, AppRoutes.checkout};

/// Switches the UI back to the kiosk's default language whenever a visit ends
/// — paid, cancelled, timed out or out of service, every way back from the
/// cart or the checkout to the home screen — so the next shopper never starts
/// in the language the previous one picked. Read once at startup to start
/// listening.
final shopperLanguageResetProvider = Provider<void>((ref) {
  ref.listen(currentRoutePathProvider, (previous, next) {
    if (next == AppRoutes.home && _visitRoutes.contains(previous)) {
      ref.read(localeControllerProvider.notifier).resetToDefault();
    }
  });
});
