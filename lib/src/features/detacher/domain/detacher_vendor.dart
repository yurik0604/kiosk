import '../../rfid/domain/reader_vendor.dart';

/// Hard-tag detachers the app can drive.
///
/// A detacher is not a standalone device: it hangs off a reader antenna port
/// and the reader decides which tags it releases, so each detacher lists the
/// [pairedReaders] it works with. Mirrors the backend `DetacherVendor` /
/// `VENDOR_DETACHERS` (`pos/models/kiosk.py`).
enum DetacherVendor {
  sensormaticIdkm1000(
    'sensormatic_idkm1000',
    'Sensormatic IDKM-1000',
    pairedReaders: {ReaderVendor.sensormaticIdx4000},
  );

  const DetacherVendor(
    this.id,
    this.displayName, {
    required this.pairedReaders,
  });

  /// Stable id used in logs.
  final String id;

  /// The backend `rfid_config.detacher.vendor` label.
  final String displayName;

  /// Readers this detacher works with.
  final Set<ReaderVendor> pairedReaders;

  /// Resolve the backend label (trimmed, case-insensitive). Null when unknown.
  static DetacherVendor? fromDisplayName(String? displayName) {
    final wanted = displayName?.trim().toLowerCase();
    if (wanted == null || wanted.isEmpty) return null;
    for (final v in values) {
      if (v.displayName.toLowerCase() == wanted) return v;
    }
    return null;
  }
}
