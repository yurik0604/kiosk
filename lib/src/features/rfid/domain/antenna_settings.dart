/// Per-antenna RF settings for one physical antenna port.
///
/// Keyed by antenna number (1-based) on the owning config. `power` and
/// `rssiThreshold` are *requests*: whether they take effect depends on the
/// reader. Some readers (e.g. the Sensormatic IDX-4000) reject LLRP power/RSSI
/// overrides and honor only their own web-UI configuration — the driver logs a
/// warning and falls back when that happens.
class AntennaSettings {
  const AntennaSettings({
    this.enabled = true,
    this.power,
    this.rssiThreshold,
  });

  /// Whether this antenna participates in inventory. Disabled antennas are
  /// excluded from the AISpec sent to the reader.
  final bool enabled;

  /// Requested transmit power in dBm. Null ⇒ use the reader/driver default.
  /// The driver maps this to the reader's power-table index; the reader clamps
  /// to its allowed range, so the actual emitted power may differ.
  final double? power;

  /// Requested peak-RSSI cut-off in dBm: tags read below this are dropped.
  /// Null ⇒ no threshold. NOTE: RSSI filtering is NOT part of core LLRP — it is
  /// a vendor extension, so this is honored only on readers that support it.
  final int? rssiThreshold;

  AntennaSettings copyWith({
    bool? enabled,
    double? power,
    int? rssiThreshold,
  }) {
    return AntennaSettings(
      enabled: enabled ?? this.enabled,
      power: power ?? this.power,
      rssiThreshold: rssiThreshold ?? this.rssiThreshold,
    );
  }

  factory AntennaSettings.fromJson(Map<String, dynamic> json) {
    return AntennaSettings(
      enabled: json['enabled'] as bool? ?? true,
      power: (json['power'] as num?)?.toDouble(),
      rssiThreshold: (json['rssi_threshold'] as num?)?.toInt(),
    );
  }

  /// Backend JSON shape (snake_case). Omits null optional fields so the payload
  /// stays minimal and round-trips cleanly.
  Map<String, dynamic> toJson() {
    return {
      'enabled': enabled,
      if (power != null) 'power': power,
      if (rssiThreshold != null) 'rssi_threshold': rssiThreshold,
    };
  }

  /// Native channel shape (camelCase), matching the Kotlin parser keys.
  Map<String, dynamic> toChannelMap() {
    return {
      'enabled': enabled,
      if (power != null) 'power': power,
      if (rssiThreshold != null) 'rssiThreshold': rssiThreshold,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is AntennaSettings &&
      other.enabled == enabled &&
      other.power == power &&
      other.rssiThreshold == rssiThreshold;

  @override
  int get hashCode => Object.hash(enabled, power, rssiThreshold);
}
