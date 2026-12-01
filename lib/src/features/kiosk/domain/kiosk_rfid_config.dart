import '../../detacher/domain/detacher_config.dart';
import '../../rfid/domain/antenna_settings.dart';
import '../../rfid/domain/cart_activation.dart';
import '../../rfid/domain/deactivation_config.dart';
import '../../rfid/domain/epc_filter.dart';
import '../../rfid/domain/reader_config.dart';
import '../../rfid/domain/reader_vendor.dart';
import '../../rfid/domain/singulation_settings.dart';

/// RFID reader configuration carried on a [Kiosk] (`rfid_config`).
///
/// Mirrors the backend `rfid_config` JSON. `antennas` is a map keyed by the
/// antenna port number (as a string, per JSON) → per-antenna settings:
///
/// ```json
/// "antennas": {
///   "1": { "enabled": true, "power": 5,  "rssi_threshold": -60 },
///   "2": { "enabled": true, "power": 18 },
///   "3": { "enabled": false }
/// }
/// ```
///
/// The legacy shape — a flat `antennas: [1,2,3,4]` list with an index-aligned
/// `power: [..]` list — is still accepted on read for backward compatibility
/// (see [_parseAntennas]); output always uses the map shape.
///
/// Post-payment tag deactivation is a nested `deactivation` object (parsed into
/// [DeactivationConfig]). When absent the step is disabled:
///
/// ```json
/// "deactivation": {
///   "method": "maskEpc",   // none | maskEpc | easBit | kill
///   "mask_word": "1111",   // maskEpc: the 16-bit hex word written into the EPC
///   "word_pointer": 2      // maskEpc: EPC-bank word to overwrite (2 = SGTIN header)
/// }
/// ```
///
/// Only `maskEpc` is implemented today (overwrites one EPC word with `mask_word`
/// on successful payment); `easBit`/`kill` are reserved for future methods and
/// treated as inactive until the native driver supports them.
///
/// The hard-tag detacher paired with the reader is a nested `detacher` object
/// (parsed into [DetacherConfig]); disabled when absent:
///
/// ```json
/// "detacher": { "enabled": true, "vendor": "Sensormatic IDKM-1000" }
/// ```
class KioskRfidConfig {
  const KioskRfidConfig({
    this.vendor = '',
    this.ip = '',
    this.port,
    this.preventDuplicates = false,
    this.antennas = const {},
    this.mask = '',
    this.cartActivation = CartActivation.disabled,
    this.singulation = SingulationSettings.cartDefault,
    this.deactivation = DeactivationConfig.disabled,
    this.detacher = DetacherConfig.disabled,
  });

  /// Reader vendor/model, e.g. `Sensormatic IDX-4000`, `Keonn AdvanReader-160`.
  /// Empty when the reader is unconfigured.
  final String vendor;

  /// Reader host/IP (LLRP devices). Empty when unconfigured.
  final String ip;

  /// Reader TCP port (LLRP standard is 5084). Null when unconfigured.
  final int? port;

  /// When true the reader suppresses repeat EPCs within an inventory run.
  final bool preventDuplicates;

  /// Per-antenna settings keyed by 1-based antenna port number.
  final Map<int, AntennaSettings> antennas;

  /// EPC mask filter string. Empty when no mask is applied.
  final String mask;

  /// Periodic read/idle "cart activation" duty cycle. Parsed from the nested
  /// `cart_activation` object in `rfid_config`; disabled when absent.
  final CartActivation cartActivation;

  /// Gen2 singulation (session + target). Parsed from the nested `singulation`
  /// object in `rfid_config`; defaults to the cart profile (S0 + dual) when
  /// absent so overlapping antennas all keep reporting a tag.
  final SingulationSettings singulation;

  /// Post-payment tag-deactivation settings (nested `deactivation` object).
  /// Disabled when absent, so kiosks that don't deactivate tags are unaffected.
  ///
  /// Example: `{ "method": "maskEpc", "mask_word": "1111", "word_pointer": 2 }`
  /// → on successful payment, overwrite EPC word 2 (the `0x3036` SGTIN header)
  /// of every basket tag with `0x1111`. See [DeactivationConfig].
  final DeactivationConfig deactivation;

  /// Hard-tag detacher paired with this reader (nested `detacher` object).
  /// Disabled when absent. See [DetacherConfig].
  final DetacherConfig detacher;

  bool get isConfigured => vendor.isNotEmpty && ip.isNotEmpty;

  factory KioskRfidConfig.fromJson(Map<String, dynamic> json) {
    final activationJson = json['cart_activation'];
    return KioskRfidConfig(
      vendor: json['vendor'] as String? ?? '',
      ip: json['ip'] as String? ?? '',
      port: (json['port'] as num?)?.toInt(),
      preventDuplicates: json['prevent_duplicates'] as bool? ?? false,
      antennas: _parseAntennas(json['antennas'], json['power']),
      mask: json['mask'] as String? ?? '',
      cartActivation: activationJson is Map<String, dynamic>
          ? CartActivation.fromJson(activationJson)
          : CartActivation.disabled,
      singulation: json['singulation'] is Map<String, dynamic>
          ? SingulationSettings.fromJson(
              json['singulation'] as Map<String, dynamic>,
            )
          : SingulationSettings.cartDefault,
      deactivation: json['deactivation'] is Map<String, dynamic>
          ? DeactivationConfig.fromJson(
              json['deactivation'] as Map<String, dynamic>,
            )
          : DeactivationConfig.disabled,
      detacher: json['detacher'] is Map<String, dynamic>
          ? DetacherConfig.fromJson(json['detacher'] as Map<String, dynamic>)
          : DetacherConfig.disabled,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'vendor': vendor,
      'ip': ip,
      'port': port,
      'prevent_duplicates': preventDuplicates,
      'antennas': {
        for (final e in antennas.entries) e.key.toString(): e.value.toJson(),
      },
      'mask': mask,
      'cart_activation': cartActivation.toJson(),
      'singulation': singulation.toJson(),
      'deactivation': deactivation.toJson(),
      'detacher': detacher.toJson(),
    };
  }

  /// Parse the `antennas` field into a port→settings map, accepting either the
  /// current map shape or the legacy `[antennas]` + `[power]` list pair.
  ///
  /// - Map shape: `{ "1": {enabled, power, rssi_threshold}, ... }`.
  /// - Legacy shape: `antennas: [1,2,3,4]` (enabled ports) with an
  ///   index-aligned `power: [..]` list; each listed port becomes enabled with
  ///   its aligned power (if present).
  static Map<int, AntennaSettings> _parseAntennas(
    dynamic antennasRaw,
    dynamic powerRaw,
  ) {
    if (antennasRaw is Map) {
      final out = <int, AntennaSettings>{};
      antennasRaw.forEach((key, value) {
        final port = int.tryParse(key.toString());
        if (port == null) return;
        if (value is Map) {
          out[port] = AntennaSettings.fromJson(
            value.map((k, v) => MapEntry(k.toString(), v)),
          );
        }
      });
      return out;
    }
    // Legacy list shape.
    if (antennasRaw is List) {
      final powers = powerRaw is List
          ? powerRaw.whereType<num>().map((n) => n.toDouble()).toList()
          : const <double>[];
      final out = <int, AntennaSettings>{};
      var i = 0;
      for (final entry in antennasRaw) {
        if (entry is num) {
          final port = entry.toInt();
          out[port] = AntennaSettings(
            enabled: true,
            power: i < powers.length ? powers[i] : null,
          );
        }
        i++;
      }
      return out;
    }
    return const {};
  }

  /// Map this server config onto the app's runtime [ReaderConfig] (the shape the
  /// native driver and settings screen consume).
  ///
  /// - [vendor] (label) → [ReaderVendor] by display name, defaulting to the
  ///   first vendor when unknown/empty.
  /// - [ip] → `host`, [port] → `port` (5084 when null).
  /// - [antennas] passes through unchanged (already port→settings).
  /// - [preventDuplicates] passes through.
  /// - [mask] → parsed into an [EpcFilter] (reader-side C1G2Filter); invalid or
  ///   empty ⇒ no reader-side filter.
  ReaderConfig toReaderConfig() {
    final resolvedVendor =
        ReaderVendor.fromDisplayName(vendor) ?? ReaderVendor.values.first;
    return ReaderConfig(
      vendor: resolvedVendor,
      host: ip,
      port: port ?? 5084,
      antennas: antennas,
      preventDuplicates: preventDuplicates,
      cartActivation: cartActivation,
      epcFilter: EpcFilter.tryParse(mask),
      singulation: singulation,
      deactivation: deactivation,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KioskRfidConfig &&
      other.vendor == vendor &&
      other.ip == ip &&
      other.port == port &&
      other.preventDuplicates == preventDuplicates &&
      _antennasEqual(other.antennas, antennas) &&
      other.mask == mask &&
      other.cartActivation == cartActivation &&
      other.singulation == singulation &&
      other.deactivation == deactivation &&
      other.detacher == detacher;

  @override
  int get hashCode => Object.hash(
        vendor,
        ip,
        port,
        preventDuplicates,
        Object.hashAll([
          for (final e in _sortedEntries(antennas)) ...[e.key, e.value],
        ]),
        mask,
        cartActivation,
        singulation,
        deactivation,
        detacher,
      );

  static List<MapEntry<int, AntennaSettings>> _sortedEntries(
    Map<int, AntennaSettings> m,
  ) =>
      m.entries.toList()..sort((a, b) => a.key.compareTo(b.key));

  static bool _antennasEqual(
    Map<int, AntennaSettings> a,
    Map<int, AntennaSettings> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}
