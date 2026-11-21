import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/network/connectivity_controller.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../transaction/data/transaction_repository.dart';
import '../domain/erp_config.dart';
import '../domain/erp_connector.dart';
import 'erp_sync_service.dart';
import 'otech/otech_api_client.dart';
import 'otech/otech_connector.dart';

final _log = AppLogger.instance;

/// The active kiosk's ERP configuration (no ERP until a kiosk is loaded).
final erpConfigProvider = Provider<ErpConfig>((ref) {
  return ref.watch(kioskControllerProvider.select((s) => s.kiosk?.erpConfig)) ??
      const ErpConfig();
});

/// The ERP connector for the active kiosk: [OtechConnector] when the kiosk's
/// `erp_config` is a complete OTECH config, otherwise [NoopErpConnector] (the
/// pre-ERP checkout behavior). Rebuilds when the kiosk or its config changes.
final erpConnectorProvider = Provider<ErpConnector>((ref) {
  final config = ref.watch(erpConfigProvider);
  final kioskId = ref.watch(kioskControllerProvider.select((s) => s.kiosk?.id));
  if (kioskId == null || config.vendor == ErpVendor.none || !config.enabled) {
    return const NoopErpConnector();
  }
  if (!config.isConfigured || config.referencePrefixFor(kioskId) == null) {
    _log.w('ERP: erp_config present but incomplete — ERP disabled ($config)');
    return const NoopErpConnector();
  }

  switch (config.vendor) {
    case ErpVendor.otech:
      final client = OtechApiClient(
        baseUri: Uri.parse(config.baseUrl),
        username: config.username,
        password: config.password,
        timeout: config.timeout,
      );
      ref.onDispose(client.close);
      _log.i('ERP: OTECH connector active ($config)');
      return OtechConnector(config: config, kioskId: kioskId, client: client);
    case ErpVendor.none:
      return const NoopErpConnector();
  }
});

final erpSyncServiceProvider = Provider<ErpSyncService>((ref) {
  return ErpSyncService(
    repository: ref.watch(transactionRepositoryProvider),
    // Read lazily per send, so a kiosk/config change applies to the next send
    // without rebuilding the service (and its in-flight claim set).
    connector: () => ref.read(erpConnectorProvider),
  );
});

/// Background drain of the ERP outbox: once at start (after re-queuing rows a
/// crash left in flight), every [interval], and whenever the network comes back.
final erpSyncWorkerProvider = Provider<ErpSyncWorker>((ref) {
  final worker = ErpSyncWorker(ref);
  ref.onDispose(worker.stop);
  // Drain when the network comes back …
  ref.listen<ConnectivityStatus>(
    connectivityControllerProvider.select((s) => s.status),
    (prev, next) {
      if (prev != ConnectivityStatus.online && next.isOnline) {
        unawaited(worker.drain());
      }
    },
  );
  // … and when a kiosk with an ERP finishes loading (or its config changes).
  ref.listen<ErpConnector>(erpConnectorProvider, (prev, next) {
    if (next.isEnabled) unawaited(worker.drain());
  });
  return worker;
});

class ErpSyncWorker {
  ErpSyncWorker(this._ref);

  final Ref _ref;

  static const Duration interval = Duration(minutes: 1);

  Timer? _timer;
  bool _draining = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _ref.read(erpSyncServiceProvider).recoverInflight();
    _timer = Timer.periodic(interval, (_) => unawaited(drain()));
    unawaited(drain());
  }

  /// One drain pass; overlapping triggers are coalesced. No-op before [start]
  /// (in-flight rows must be recovered first).
  Future<void> drain() async {
    if (!_started || _draining) return;
    _draining = true;
    try {
      final posted = await _ref.read(erpSyncServiceProvider).drainDue();
      if (posted > 0) _log.i('ERP sync worker: posted $posted sale(s)');
    } catch (e, st) {
      _log.e('ERP sync worker: drain failed', error: e, stackTrace: st);
    } finally {
      _draining = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
