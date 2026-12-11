import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/locale/locale_controller.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/theme/accent_color.dart';
import '../../../core/theme/appearance_controller.dart';
import '../../auth/data/auth_controller.dart';
import '../../auth/data/secure_storage.dart';
import '../../catalog/data/catalog_sync_controller.dart';
import '../../detacher/data/detacher_registry.dart';
import '../../detacher/data/detacher_warm_up.dart';
import '../../group/data/group_controller.dart';
import '../../printer/data/printer_controller.dart';
import '../../rfid/data/rfid_reader_controller.dart';
import '../../transaction/data/receipt_number_service.dart';
import '../domain/kiosk.dart';
import '../domain/kiosk_scan_mode.dart';
import '../domain/kiosk_state.dart';
import 'kiosk_service.dart';

final _log = AppLogger.instance;

/// Owns the device's kiosk state (the `Kiosks` swagger entity) — globally
/// available via [kioskControllerProvider].
///
/// The kiosk is fetched from `GET v1/kiosks/me/` right after a successful
/// login/session-restore (the backend resolves it from the bearer token). This
/// model is essential to kiosk functionality: if it can't be resolved (404 /
/// 500 / no kiosk), [initialize] returns `false` and the loading flow blocks the
/// home screen (see the kiosk-not-defined screen).
///
/// The resolved kiosk is persisted to secure storage so it's available offline
/// and instantly on the next boot.
class KioskController extends Notifier<KioskStateData> {
  final SecureStorage _storage = SecureStorage();

  @override
  KioskStateData build() => const KioskStateData.unknown();

  KioskService get _service => ref.read(kioskServiceProvider);

  /// Fetch and initialize the device's kiosk after authentication.
  ///
  /// Returns `true` when a kiosk is ready (freshly fetched OR restored from
  /// cache when the network is momentarily unavailable), `false` when the kiosk
  /// is not defined / can't be loaded and there is no usable cache — in which
  /// case the caller must NOT open the home screen.
  Future<bool> initialize() async {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated) {
      _log.w('KioskController: not authenticated; cannot resolve kiosk');
      state = const KioskStateData.error('Not authenticated');
      return false;
    }

    final slug = auth.user?.tenantSlug;
    _detacherPrep = null;
    _detacherPrepKey = null;

    // Restore the cache first so a momentary network blip doesn't lock a device
    // that was already provisioned. A fresh fetch still runs and wins.
    final cached = await _readCachedKiosk();
    if (cached != null && cached.id != 0) {
      state = KioskStateData.ready(cached);
      // Configure the reader + printer from the cached server config immediately
      // so an offline boot still works; a fresh fetch re-inits below.
      _initReaderFromKiosk(cached);
      _initPrinterFromKiosk(cached);
      _initLanguageFromKiosk(cached);
      _initAppearanceFromKiosk(cached);
    } else {
      state = const KioskStateData.loading();
    }

    try {
      final kiosk = await _service.fetchMyKiosk(tenantSlug: slug);

      // The kiosk object IS the device's identity. If the freshly-resolved
      // kiosk has a different primary key than the one the local data was built
      // for, this device now represents a DIFFERENT kiosk — wipe all local data
      // (catalog + group) and re-init from scratch. Same kiosk id (even if its
      // group/config changed) keeps the catalog, which is merely outdated at
      // worst and self-heals on the next sync.
      if (cached != null && cached.id != 0 && cached.id != kiosk.id) {
        _log.i('KioskController: resolved kiosk ${kiosk.id} differs from '
            'cached kiosk ${cached.id} — wiping local data for the new kiosk');
        await _wipeForNewKiosk();
      }

      // Before any sale can start: a wiped or replaced device continues the
      // kiosk's receipt series above what the backend already holds.
      _syncReceiptCounter(kiosk);
      state = KioskStateData.ready(kiosk);
      await _persist(kiosk);
      // Server is the source of truth: (re)initialize the reader + printer from
      // the fresh config, overriding any cached/local runtime state.
      _initReaderFromKiosk(kiosk);
      _initPrinterFromKiosk(kiosk);
      _initLanguageFromKiosk(kiosk);
      _initAppearanceFromKiosk(kiosk);
      _log.i('KioskController: kiosk ${kiosk.id} initialized');
      return true;
    } on KioskUnavailableException catch (e) {
      // A definitive "not defined" (404) invalidates any stale cache — the
      // kiosk was removed/reassigned. Block regardless of cache.
      if (e.notDefined) {
        await _storage.delete(AppConfig.kioskStorageKey);
        state = KioskStateData.error(e.message, reason: e.reason);
        _log.w('KioskController: kiosk not defined for the current user');
        return false;
      }
      // Server error / network: fall back to cache if we have one.
      if (state.isReady) {
        _log.w('KioskController: fetch failed (${e.message}); '
            'using cached kiosk ${state.kioskId}');
        return true;
      }
      state = KioskStateData.error(e.message, reason: e.reason);
      _log.w('KioskController: kiosk unavailable and no cache: ${e.message}');
      return false;
    } catch (e, st) {
      _log.e('KioskController: unexpected fetch error', error: e, stackTrace: st);
      if (state.isReady) return true;
      state = KioskStateData.error(
        e.toString(),
        reason: KioskFailureReason.serverError,
      );
      return false;
    }
  }

  void _syncReceiptCounter(Kiosk kiosk) {
    try {
      ref
          .read(receiptNumberServiceProvider)
          .ensureAbove(kioskId: kiosk.id, seq: kiosk.lastReceiptSeq);
    } catch (e, st) {
      _log.e(
        'KioskController: could not sync the receipt counter',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Peek the cached kiosk from storage WITHOUT committing it to state. Returns
  /// null when there's no cache or it can't be parsed (clearing bad data).
  Future<Kiosk?> _readCachedKiosk() async {
    try {
      final raw = await _storage.read(AppConfig.kioskStorageKey);
      if (raw == null || raw.isEmpty) return null;
      return Kiosk.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      _log.w('KioskController: failed to read cached kiosk: $e');
      await _storage.delete(AppConfig.kioskStorageKey);
      return null;
    }
  }

  Future<void> _persist(Kiosk kiosk) async {
    try {
      await _storage.write(
        AppConfig.kioskStorageKey,
        jsonEncode(kiosk.toJson()),
      );
    } catch (e) {
      _log.w('KioskController: failed to persist kiosk: $e');
    }
  }

  /// (Re)configure the RFID reader from the kiosk's server `rfid_config`.
  ///
  /// Fire-and-forget: reader connect must never block the kiosk gate. The reader
  /// controller treats the server config as the source of truth (see
  /// `RfidReaderController.initFromServer`), so this overrides any prior runtime
  /// state on every boot.
  ///
  /// A barcode-only kiosk (`scan_mode` = barcode) never connects
  /// the reader (nor prepares its detacher): a reader an earlier config
  /// connected is released instead.
  void _initReaderFromKiosk(Kiosk kiosk) {
    if (!kiosk.scanMode.usesRfidReader) {
      _log.i('KioskController: barcode scan mode — skipping reader init');
      unawaited(ref.read(rfidReaderControllerProvider.notifier).release());
      return;
    }
    final readerConfig = kiosk.rfidConfig.toReaderConfig();
    unawaited(
      _detacherPrepFor(kiosk)
          .then(
            (_) => ref
                .read(rfidReaderControllerProvider.notifier)
                .initFromServer(readerConfig),
          )
          .catchError((Object e, StackTrace st) {
        _log.w('KioskController: reader init from rfid_config failed: $e');
      }),
    );
  }

  /// The detacher preparation of this boot — shared by the cached and the
  /// fetched kiosk, which both start the reader.
  Future<void>? _detacherPrep;

  /// The reader and detacher settings [_detacherPrep] runs for.
  String? _detacherPrepKey;

  /// Bumped when the settings change, so an older preparation stops retrying.
  int _detacherPrepGeneration = 0;

  /// The detacher preparation for [kiosk]'s settings: the running one when
  /// they are unchanged (the cached and the fetched kiosk usually agree),
  /// otherwise a new one — e.g. the reader moved to a new address.
  Future<void> _detacherPrepFor(Kiosk kiosk) {
    final rfid = kiosk.rfidConfig;
    final key = '${rfid.vendor}|${rfid.ip}|${rfid.detacher}';
    final running = _detacherPrep;
    if (running != null && key == _detacherPrepKey) return running;
    _detacherPrepKey = key;
    final generation = ++_detacherPrepGeneration;
    return _detacherPrep = _prepareDetacher(
      kiosk,
      isCancelled: () => generation != _detacherPrepGeneration,
    );
  }

  /// Before the kiosk takes the reader, for a detacher that drives the reader
  /// itself: end a session left open and warm the detacher up (see
  /// [warmUpDetacher]), waiting for a reader that is still booting. Never
  /// throws.
  Future<void> _prepareDetacher(
    Kiosk kiosk, {
    required bool Function() isCancelled,
  }) async {
    final detacher = DetacherSelection.select(
      kiosk.rfidConfig,
      posId: kiosk.name,
    ).detacher;
    if (detacher == null) return;
    try {
      if (detacher.needsReaderHandover) {
        await warmUpDetacher(detacher, isCancelled: isCancelled);
      }
    } finally {
      detacher.dispose();
    }
  }

  /// (Re)configure the receipt printer from the kiosk's server `printer_config`.
  ///
  /// The printer controller treats the server config as the source of truth (see
  /// `PrinterController.initFromServer`), so this overrides any prior runtime
  /// state on every boot — mirroring [_initReaderFromKiosk].
  void _initPrinterFromKiosk(Kiosk kiosk) {
    final printerConfig = kiosk.printerConfig.toPrinterConfig();
    unawaited(
      ref
          .read(printerControllerProvider.notifier)
          .initFromServer(printerConfig)
          .catchError((Object e, StackTrace st) {
        _log.w('KioskController: printer init from printer_config failed: $e');
      }),
    );
  }

  /// Apply the kiosk's default UI language from the server `preferences` on
  /// init/restart.
  ///
  /// The server default is the source of truth at boot: it overrides whatever
  /// locale the previous session ended on. A shopper's on-screen language
  /// switch persists only until the next init/restart, at which point this
  /// re-applies the default (see `LocaleController.applyDefaultLanguage`).
  void _initLanguageFromKiosk(Kiosk kiosk) {
    ref
        .read(localeControllerProvider.notifier)
        .applyDefaultLanguage(kiosk.preferences.effectiveDefaultLanguage);
  }

  /// Applies the main color set in the dashboard (and keeps it on the device
  /// for the next boot). None sent (an older backend): the device keeps its own.
  void _initAppearanceFromKiosk(Kiosk kiosk) {
    final name = kiosk.preferences.mainColor;
    if (name == null) return;
    final accent = AccentColor.fromName(name);
    if (accent.name != name) {
      _log.w(
        'KioskController: unknown main color "$name" — using ${accent.name}',
      );
    }
    unawaited(
      ref.read(appearanceControllerProvider.notifier).setAccent(accent),
    );
  }

  /// Wipe all kiosk-scoped local data when the device is (re)assigned to a
  /// DIFFERENT kiosk. The kiosk object is the device's identity; a new kiosk id
  /// means the catalog + group belong to a different context and must be
  /// discarded so everything re-initializes fresh for the new kiosk.
  ///
  /// The kiosk cache itself is left for [initialize] to overwrite with the fresh
  /// kiosk immediately after this returns.
  Future<void> _wipeForNewKiosk() async {
    try {
      await ref.read(catalogSyncControllerProvider.notifier).reset();
    } catch (e) {
      _log.w('KioskController: failed to reset catalog on kiosk switch: $e');
    }
    try {
      await ref.read(groupControllerProvider.notifier).clear();
    } catch (e) {
      _log.w('KioskController: failed to clear group on kiosk switch: $e');
    }
  }

  /// Clear kiosk state and storage (on logout).
  Future<void> clear() async {
    await _storage.delete(AppConfig.kioskStorageKey);
    state = const KioskStateData.unknown();
  }
}

final kioskControllerProvider =
    NotifierProvider<KioskController, KioskStateData>(KioskController.new);

/// How shoppers put items into the cart on this kiosk (its
/// `scan_mode`); [KioskScanMode.fallback] until the kiosk resolves.
final kioskScanModeProvider = Provider<KioskScanMode>(
  (ref) =>
      ref.watch(
        kioskControllerProvider.select((s) => s.kiosk?.scanMode),
      ) ??
      KioskScanMode.fallback,
);
