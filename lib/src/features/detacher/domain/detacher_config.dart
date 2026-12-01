/// The EPC bits a detacher sets (to 1) to mark a released tag as sold.
///
/// A detacher sets a window of bits — it never writes a chosen value.
enum DetacherSoldMark {
  /// The first 16 EPC bits — the detacher default (e.g. `3036…` → `FFFF…`).
  firstWord('firstWord'),

  /// Only the SGTIN filter bit (EPC bit 10), keeping GTIN and serial.
  filterBit('filterBit');

  const DetacherSoldMark(this.id);

  /// The backend `sold_mark` value.
  final String id;

  /// Resolve the backend value; unknown or absent → [firstWord] (the detacher
  /// default).
  static DetacherSoldMark fromId(String? id) {
    for (final m in values) {
      if (m.id == id) return m;
    }
    return firstWord;
  }
}

/// Hard-tag detacher settings, parsed from the nested `rfid_config.detacher`
/// object.
///
/// ```json
/// "detacher": {
///   "enabled": true,
///   "vendor": "Sensormatic IDKM-1000",
///   "sold_mark": "firstWord"
/// }
/// ```
///
/// When absent (older backends) the detacher is disabled, so kiosks without one
/// are unaffected. The backend only accepts `enabled` with a vendor that works
/// with the kiosk's reader; the app re-checks that pairing before using it (see
/// `DetacherSelection`).
class DetacherConfig {
  const DetacherConfig({
    this.enabled = false,
    this.vendor = '',
    this.soldMark = DetacherSoldMark.firstWord,
  });

  static const disabled = DetacherConfig();

  /// Run the detach step after the receipt is printed or sent.
  final bool enabled;

  /// Detacher model label, e.g. `Sensormatic IDKM-1000`. Empty when none is
  /// chosen.
  final String vendor;

  /// How the detacher marks a released tag as sold.
  final DetacherSoldMark soldMark;

  factory DetacherConfig.fromJson(Map<String, dynamic> json) {
    return DetacherConfig(
      enabled: json['enabled'] as bool? ?? false,
      vendor: (json['vendor'] as String? ?? '').trim(),
      soldMark: DetacherSoldMark.fromId(json['sold_mark'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'vendor': vendor,
    'sold_mark': soldMark.id,
  };

  @override
  bool operator ==(Object other) =>
      other is DetacherConfig &&
      other.enabled == enabled &&
      other.vendor == vendor &&
      other.soldMark == soldMark;

  @override
  int get hashCode => Object.hash(enabled, vendor, soldMark);

  @override
  String toString() =>
      'DetacherConfig(enabled=$enabled, vendor=$vendor, '
      'soldMark=${soldMark.id})';
}
