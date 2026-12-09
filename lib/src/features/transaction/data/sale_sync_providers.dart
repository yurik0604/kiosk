import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/network/authed_api_client.dart';
import '../../../core/network/connectivity_controller.dart';
import '../../auth/data/auth_controller.dart';
import '../../kiosk/data/kiosk_controller.dart';
import 'sale_api.dart';
import 'sale_sync_service.dart';
import 'transaction_repository.dart';

final _log = AppLogger.instance;

final saleApiProvider = Provider<SaleApi>((ref) {
  return HttpSaleApi(
    client: ref.watch(authedApiClientProvider),
    // Read per call: the tenant is known only after login.
    tenantSlug: () => ref.read(authControllerProvider).user?.tenantSlug,
  );
});

final saleSyncServiceProvider = Provider<SaleSyncService>((ref) {
  return SaleSyncService(
    repository: ref.watch(transactionRepositoryProvider),
    api: () => ref.read(saleApiProvider),
    belongsHere: (record) {
      final kiosk = ref.read(kioskControllerProvider).kiosk;
      final tenant = ref.read(authControllerProvider).user?.tenantSlug;
      return kiosk != null &&
          record.kioskId == kiosk.id &&
          (record.tenantSlug == null || record.tenantSlug == tenant);
    },
  );
});

/// Background delivery of sale reports to the backend: once at start (after
/// re-queuing reports a crash left in flight), every [SaleSyncWorker.interval],
/// whenever the network comes back (then every waiting report goes at once,
/// whatever its backoff), and when the kiosk finishes loading.
final saleSyncWorkerProvider = Provider<SaleSyncWorker>((ref) {
  final worker = SaleSyncWorker(ref);
  ref.onDispose(worker.stop);
  ref.listen<ConnectivityStatus>(
    connectivityControllerProvider.select((s) => s.status),
    (prev, next) {
      if (prev != ConnectivityStatus.online && next.isOnline) {
        unawaited(worker.drain(retryAll: true));
      }
    },
  );
  ref.listen<int?>(kioskControllerProvider.select((s) => s.kiosk?.id), (
    prev,
    next,
  ) {
    if (next != null) unawaited(worker.drain());
  });
  return worker;
});

class SaleSyncWorker {
  SaleSyncWorker(this._ref);

  final Ref _ref;

  static const Duration interval = Duration(minutes: 1);

  /// How often old payment attempts are cleared while the app keeps running
  /// (a kiosk can go weeks without a restart).
  static const Duration attemptCleanupInterval = Duration(days: 1);

  Timer? _timer;
  bool _draining = false;
  bool _started = false;
  DateTime? _lastAttemptCleanup;

  void start() {
    if (_started) return;
    _started = true;
    final service = _ref.read(saleSyncServiceProvider);
    service.recoverInflight();
    service.parkLegacyRows();
    service.removeSyncedSales();
    _removeOldAttemptsIfDue();
    _timer = Timer.periodic(interval, (_) {
      _removeOldAttemptsIfDue();
      unawaited(drain());
    });
    unawaited(drain());
  }

  void _removeOldAttemptsIfDue() {
    final now = DateTime.now();
    final last = _lastAttemptCleanup;
    if (last != null && now.difference(last) < attemptCleanupInterval) return;
    _lastAttemptCleanup = now;
    try {
      _ref.read(saleSyncServiceProvider).removeOldAttempts();
    } catch (e, st) {
      _log.e(
        'Sale sync worker: attempt cleanup failed',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// One pass; overlapping triggers are coalesced. No-op before [start] or
  /// while nobody is signed in (the API needs a token and a tenant).
  /// [retryAll] sends every waiting report, ignoring its backoff (the network
  /// came back).
  Future<void> drain({bool retryAll = false}) async {
    if (!_started || _draining) return;
    if (_ref.read(authControllerProvider).user == null) return;
    _draining = true;
    try {
      final service = _ref.read(saleSyncServiceProvider);
      final sent = retryAll
          ? await service.retryAll()
          : await service.drainDue();
      if (sent > 0) _log.i('Sale sync worker: delivered $sent report(s)');
    } catch (e, st) {
      _log.e('Sale sync worker: drain failed', error: e, stackTrace: st);
    } finally {
      _draining = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
