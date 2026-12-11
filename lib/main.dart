import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'src/core/barcode/barcode_scanner_service.dart';
import 'src/core/config/app_config.dart';
import 'src/core/config/app_version.dart';
import 'src/core/config/build_stamp.dart';
import 'src/core/database/object_box.dart';
import 'src/core/logging/app_logger.dart';
import 'src/core/locale/locale_controller.dart';
import 'src/core/locale/shopper_language_reset.dart';
import 'src/core/network/connectivity_controller.dart';
import 'src/core/router/app_router.dart';
import 'src/core/theme/app_theme.dart';
import 'src/core/theme/appearance_controller.dart';
import 'src/core/theme/ui_scale.dart';
import 'src/features/catalog/data/catalog_repository.dart';
import 'src/features/catalog/data/catalog_sync_controller.dart';
import 'src/features/checkout/data/payment_recovery_service.dart';
import 'src/features/checkout/data/payment_terminal_registry.dart';
import 'src/features/device_info/data/device_info_service.dart';
import 'src/features/push/data/push_controller.dart';
import 'src/features/push/data/server_event_dispatcher.dart';
import 'src/features/transaction/data/sale_sync_providers.dart';
import 'src/l10n/generated/app_localizations.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The bundled Rubik font is under the SIL OFL, which travels with it.
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/rubik/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Rubik'], ofl);
  });
  // Anything older than this was left by a previous run (payment recovery).
  final bootTime = DateTime.now();

  await dotenv.load(fileName: AppConfig.envFile);
  AppLogger.instance.i(
    'Boot: ENV=${AppConfig.env} BASE_URL=${AppConfig.baseUrl} '
    'build=$kBuildStamp',
  );

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  WakelockPlus.enable();

  final objectBox = await ObjectBox.create();

  final container = ProviderContainer(
    overrides: [objectBoxProvider.overrideWithValue(objectBox)],
  );

  // Reader config now comes from the kiosk's server rfid_config after login
  // (see KioskController._initReaderFromKiosk), so there's no storage-based
  // reader auto-connect at boot anymore.

  // The Appearance color, before the first frame: no blue flash on a kiosk
  // set to black.
  await container.read(appearanceControllerProvider.notifier).load();

  // Resolve the app version now, so a sale recorded later reads it at once.
  unawaited(
    container
        .read(appVersionProvider.future)
        .then((v) => AppLogger.instance.i('Boot: version $v'))
        .catchError((Object e) {
          AppLogger.instance.w('Boot: app version unavailable: $e');
        }),
  );

  // The USB barcode scanner is listened to for the whole run, in every scan
  // mode; each screen that takes scans (the cart, the catalog) claims them.
  container.read(barcodeScannerServiceProvider);

  // Fire-and-forget: start watching OS network status for the indicator.
  unawaited(container.read(connectivityControllerProvider.notifier).start());

  // Background delivery of sale reports to the backend (the system of record,
  // which posts them to the group's ERP).
  container.read(saleSyncWorkerProvider).start();

  // Keep the payment terminal live for the whole run: once the kiosk's config
  // names the payment software (Synqpay, …) its adapter is built and connects
  // to the terminal, and it is rebuilt whenever that config or the pairing
  // changes — not first when a shopper pays.
  container.listen(paymentTerminalSelectionProvider, (_, _) {});

  // Resolve card payments a previous run left mid-charge (crash, power loss):
  // ask the terminal what happened, void charges whose sale never completed,
  // and flag anything unresolvable for staff. New charges wait for this.
  unawaited(
    container
        .read(paymentRecoveryServiceProvider)
        .recoverInterrupted(before: bootTime),
  );

  runApp(
    UncontrolledProviderScope(container: container, child: const KioskApp()),
  );

  // Keep the catalog current without staff: route server push events to the
  // features that act on them, run a pending catalog update once the kiosk
  // is idle, and re-check when the app resumes. Return to the kiosk's
  // language after every visit. Then connect to FCM (in the background: it
  // needs the network, and the kiosk works without it).
  container
    ..read(serverEventDispatcherProvider)
    ..read(catalogAutoSyncProvider)
    ..read(shopperLanguageResetProvider);
  unawaited(container.read(pushControllerProvider.notifier).start());

  // Log the device, its GPU and the rendering engine Flutter selected. Read
  // after the first frame: by then the engine has picked (and logged) it.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(container.read(deviceInfoProvider.future));
  });
}

class KioskApp extends ConsumerWidget {
  const KioskApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeControllerProvider);
    final router = ref.watch(appRouterProvider);
    final accent = ref.watch(appearanceControllerProvider);
    return MaterialApp.router(
      title: 'Kiosk',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(locale: locale, accent: accent),
      darkTheme: AppTheme.dark(locale: locale, accent: accent),
      themeMode: ThemeMode.light,
      locale: locale,
      supportedLocales: supportedAppLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: router,
      // A screen bigger than the 10" design tablet shows the tablet layout
      // scaled up ([UiScale]); within it, titles and buttons follow the
      // (design-sized) screen. MediaQuery only exists below MaterialApp,
      // hence here.
      builder: (context, child) => UiScale(
        child: Builder(
          builder: (context) {
            final size = MediaQuery.sizeOf(context);
            final titleScale = AppTheme.titleScaleFor(size);
            final controlScale = AppTheme.controlScaleFor(size);
            final content = child ?? const SizedBox.shrink();
            if (titleScale == 1.0 && controlScale == 1.0) return content;
            return Theme(
              data: AppTheme.light(
                locale: locale,
                titleScale: titleScale,
                controlScale: controlScale,
                accent: accent,
              ),
              child: content,
            );
          },
        ),
      ),
    );
  }
}
