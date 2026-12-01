import 'antenna_settings.dart';
import 'cart_activation.dart';
import 'deactivation_config.dart';
import 'epc_filter.dart';
import 'reader_vendor.dart';
import 'singulation_settings.dart';

class ReaderConfig {
  const ReaderConfig({
    required this.vendor,
    required this.host,
    this.port = 5084,
    this.antennas = const {},
    this.preventDuplicates = true,
    this.cartActivation = CartActivation.disabled,
    this.epcFilter,
    this.singulation = SingulationSettings.cartDefault,
    this.deactivation = DeactivationConfig.disabled,
  });

  /// Which driver/plugin handles this reader.
  final ReaderVendor vendor;

  /// IPv4/host of the reader (LLRP devices) or empty for SDK-managed transports.
  final String host;

  /// Standard LLRP TCP port is 5084.
  final int port;

  /// Per-antenna settings keyed by 1-based antenna port number. Only enabled
  /// antennas participate in inventory; each carries its own requested power
  /// and (optional) RSSI threshold. Empty ⇒ let the reader use all antennas at
  /// its own configured power.
  final Map<int, AntennaSettings> antennas;

  /// When true the native driver suppresses repeat EPCs within the current
  /// inventory run. List clears on every `startInventory`.
  final bool preventDuplicates;

  /// Periodic read/idle "cart activation" duty cycle applied when inventory is
  /// started from the cart. Passed as `startInventory` arguments — NOT part of
  /// the connect payload ([toChannelMap]). Disabled ⇒ continuous read.
  final CartActivation cartActivation;

  /// Optional reader-side EPC inventory filter (LLRP `C1G2Filter`): the reader
  /// drops non-matching tags before reporting. Null ⇒ no reader-side filter
  /// (the app-side prefix/barcode filter still applies).
  final EpcFilter? epcFilter;

  /// Gen2 singulation (session + target) pushed over LLRP. Defaults to the cart
  /// profile (S0 + dual target) so overlapping antennas all keep reporting a
  /// tag; honored only by readers that accept the LLRP singulation control.
  final SingulationSettings singulation;

  /// Post-payment tag-deactivation settings. Carried in the connect payload so
  /// the native driver knows how to deactivate paid tags. Disabled by default.
  final DeactivationConfig deactivation;

  /// Enabled antenna port numbers, ascending. Empty when [antennas] is empty
  /// (⇒ reader uses all antennas).
  List<int> get enabledAntennas =>
      (antennas.entries.where((e) => e.value.enabled).map((e) => e.key).toList()
        ..sort());

  ReaderConfig copyWith({
    ReaderVendor? vendor,
    String? host,
    int? port,
    Map<int, AntennaSettings>? antennas,
    bool? preventDuplicates,
    CartActivation? cartActivation,
    EpcFilter? epcFilter,
    SingulationSettings? singulation,
    DeactivationConfig? deactivation,
  }) {
    return ReaderConfig(
      vendor: vendor ?? this.vendor,
      host: host ?? this.host,
      port: port ?? this.port,
      antennas: antennas ?? this.antennas,
      preventDuplicates: preventDuplicates ?? this.preventDuplicates,
      cartActivation: cartActivation ?? this.cartActivation,
      epcFilter: epcFilter ?? this.epcFilter,
      singulation: singulation ?? this.singulation,
      deactivation: deactivation ?? this.deactivation,
    );
  }

  /// Connect-time payload. Intentionally excludes [cartActivation]: the duty
  /// cycle is a `startInventory` argument, not a connect parameter.
  ///
  /// `antennas` is sent as a map keyed by the antenna number *as a string*
  /// (channel/JSON map keys are strings) → per-antenna settings map.
  Map<String, dynamic> toChannelMap() => {
        'vendor': vendor.id,
        'host': host,
        'port': port,
        'antennas': {
          for (final e in antennas.entries)
            e.key.toString(): e.value.toChannelMap(),
        },
        'preventDuplicates': preventDuplicates,
        'epcFilter': epcFilter?.toChannelMap(),
        'singulation': singulation.toChannelMap(),
        'deactivation': deactivation.toChannelMap(),
      };

  /// Value equality, so an unchanged config can be recognized (and an existing
  /// connection kept) when the same settings are applied again.
  @override
  bool operator ==(Object other) =>
      other is ReaderConfig &&
      other.vendor == vendor &&
      other.host == host &&
      other.port == port &&
      _antennasEqual(other.antennas, antennas) &&
      other.preventDuplicates == preventDuplicates &&
      other.cartActivation == cartActivation &&
      other.epcFilter == epcFilter &&
      other.singulation == singulation &&
      other.deactivation == deactivation;

  @override
  int get hashCode => Object.hash(
        vendor,
        host,
        port,
        Object.hashAllUnordered(
          antennas.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        preventDuplicates,
        cartActivation,
        epcFilter,
        singulation,
        deactivation,
      );

  static bool _antennasEqual(
    Map<int, AntennaSettings> a,
    Map<int, AntennaSettings> b,
  ) =>
      a.length == b.length &&
      a.entries.every((e) => b[e.key] == e.value);
}
