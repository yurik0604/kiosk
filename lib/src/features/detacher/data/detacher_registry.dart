import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../kiosk/domain/kiosk_rfid_config.dart';
import '../../rfid/domain/reader_vendor.dart';
import '../domain/detacher.dart';
import '../domain/detacher_config.dart';
import '../domain/detacher_vendor.dart';
import 'sensormatic_pos_detacher.dart';

final _log = AppLogger.instance;

/// What an adapter needs to reach its detacher.
class DetacherContext {
  const DetacherContext({
    required this.readerHost,
    required this.posId,
    required this.config,
  });

  /// Host/IP of the paired reader (`rfid_config.ip`).
  final String readerHost;

  /// This kiosk's id towards the detacher (its name, e.g. `kiosk5`).
  final String posId;

  /// The kiosk's detacher settings.
  final DetacherConfig config;
}

/// Builds the adapter for one detacher vendor.
typedef DetacherBuilder = Detacher Function(DetacherContext context);

/// The detacher adapters this app ships.
///
/// Adding a vendor: add it to [DetacherVendor] with the readers it pairs with,
/// implement [Detacher] over its SDK/API, register it here, and add the same
/// label to the backend's `DetacherVendor` / `VENDOR_DETACHERS`.
final Map<DetacherVendor, DetacherBuilder> detacherAdapters =
    Map.unmodifiable(<DetacherVendor, DetacherBuilder>{
      DetacherVendor.sensormaticIdkm1000: (context) => SensormaticPosDetacher(
        host: context.readerHost,
        posId: context.posId,
        soldMark: context.config.soldMark,
      ),
    });

enum DetacherSelectionStatus {
  /// The kiosk (and so its reader config) hasn't loaded yet.
  pending,

  /// The kiosk has no detacher, or it is switched off.
  disabled,

  /// The configured detacher has no adapter in this build, or the reader has no
  /// address to reach it through.
  unsupported,

  /// The configured detacher does not work with the kiosk's reader.
  unpaired,

  /// A detacher is configured, paired and in use.
  ready,
}

/// Which detacher the kiosk uses, and why when there is none.
class DetacherSelection {
  const DetacherSelection._(
    this.status,
    this.vendor,
    this.detacher,
    this.reason,
  );

  /// A detacher in use — for injecting an adapter built elsewhere (tests,
  /// provider overrides).
  const DetacherSelection.ready(Detacher this.detacher)
    : status = DetacherSelectionStatus.ready,
      vendor = '',
      reason = '';

  final DetacherSelectionStatus status;

  /// The configured vendor label ('' when none).
  final String vendor;

  /// The detacher to use; null unless [isAvailable].
  final Detacher? detacher;

  /// Why no detacher is in use ('' when [isAvailable]).
  final String reason;

  /// The checkout runs the detach step.
  bool get isAvailable => status == DetacherSelectionStatus.ready;

  /// Picks the adapter for [rfid]; null [rfid] means the kiosk isn't loaded.
  /// Fails closed: an unknown detacher, or one the reader can't drive, is
  /// refused rather than tried.
  factory DetacherSelection.select(
    KioskRfidConfig? rfid, {
    required String posId,
    Map<DetacherVendor, DetacherBuilder>? adapters,
  }) {
    if (rfid == null) {
      return const DetacherSelection._(
        DetacherSelectionStatus.pending,
        '',
        null,
        'kiosk not loaded',
      );
    }
    final config = rfid.detacher;
    if (!config.enabled) {
      return DetacherSelection._(
        DetacherSelectionStatus.disabled,
        config.vendor,
        null,
        'the detacher is turned off',
      );
    }
    final vendor = DetacherVendor.fromDisplayName(config.vendor);
    final builder = vendor == null
        ? null
        : (adapters ?? detacherAdapters)[vendor];
    if (vendor == null || builder == null) {
      return DetacherSelection._(
        DetacherSelectionStatus.unsupported,
        config.vendor,
        null,
        'no adapter for detacher "${config.vendor}"',
      );
    }
    final reader = ReaderVendor.fromDisplayName(rfid.vendor);
    if (reader == null || !vendor.pairedReaders.contains(reader)) {
      return DetacherSelection._(
        DetacherSelectionStatus.unpaired,
        config.vendor,
        null,
        '"${config.vendor}" does not work with reader "${rfid.vendor}"',
      );
    }
    if (rfid.ip.isEmpty) {
      return DetacherSelection._(
        DetacherSelectionStatus.unsupported,
        config.vendor,
        null,
        'the reader has no address',
      );
    }
    return DetacherSelection._(
      DetacherSelectionStatus.ready,
      config.vendor,
      builder(
        DetacherContext(readerHost: rfid.ip, posId: posId, config: config),
      ),
      '',
    );
  }
}

/// The kiosk's detacher, rebuilt when its reader config changes (the previous
/// adapter is disposed on the way out).
final detacherSelectionProvider = Provider<DetacherSelection>((ref) {
  final kiosk = ref.watch(
    kioskControllerProvider.select((s) {
      final k = s.kiosk;
      return k == null ? null : (rfid: k.rfidConfig, posId: k.name);
    }),
  );
  final selection = DetacherSelection.select(
    kiosk?.rfid,
    posId: kiosk?.posId ?? '',
  );
  if (selection.status == DetacherSelectionStatus.ready) {
    _log.i('Detacher: ready (vendor "${selection.vendor}")');
  } else if (selection.status == DetacherSelectionStatus.unsupported ||
      selection.status == DetacherSelectionStatus.unpaired) {
    _log.w('Detacher: ${selection.status.name} — ${selection.reason}');
  }
  ref.onDispose(() => selection.detacher?.dispose());
  return selection;
});
