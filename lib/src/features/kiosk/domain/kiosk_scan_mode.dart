/// How shoppers put items into the cart on this kiosk (`scan_mode`).
enum KioskScanMode {
  /// The RFID reader connects at boot and reads the tags of the items placed
  /// in the bin; a barcode scan adds an item too.
  rfid('rfid'),

  /// No RFID reader: the shopper scans each item's barcode, one by one. The
  /// reader is never connected.
  barcode('barcode');

  const KioskScanMode(this.wireId);

  /// The backend's value.
  final String wireId;

  /// The mode a kiosk uses when its settings name none (an older backend).
  static const KioskScanMode fallback = KioskScanMode.rfid;

  /// Whether this kiosk connects and runs the RFID reader.
  bool get usesRfidReader => this == KioskScanMode.rfid;

  /// The mode for the backend's [raw] value; [fallback] for a missing or
  /// unknown one (a newer backend's mode this app doesn't know).
  static KioskScanMode parse(Object? raw) {
    final value = raw is String ? raw.trim() : null;
    for (final mode in values) {
      if (mode.wireId == value) return mode;
    }
    return fallback;
  }
}
