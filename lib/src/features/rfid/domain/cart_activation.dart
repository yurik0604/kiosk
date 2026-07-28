/// How the native duty cycle is executed when [CartActivation.cycleActivation].
enum DutyCycleMode {
  /// The app/native side toggles START_ROSPEC / STOP_ROSPEC on a timer.
  /// Firmware-proof: uses only commands the reader already accepts.
  host('host'),

  /// The reader self-cycles via an LLRP Periodic ROSpec start trigger +
  /// AISpec duration stop. "More correct" but some firmware (e.g. IDX-4000)
  /// may reject the periodic trigger.
  native('native');

  const DutyCycleMode(this.id);

  /// Stable wire id sent over the platform channel and stored in config.
  final String id;

  static DutyCycleMode fromId(String? id) {
    switch (id) {
      case 'native':
        return DutyCycleMode.native;
      case 'host':
      default:
        return DutyCycleMode.host;
    }
  }
}

/// Periodic "cart activation" inventory: read for [readMs], pause for [idleMs],
/// repeat — instead of reading continuously.
///
/// Passed as arguments to `startInventory`. When [cycleActivation] is false the
/// reader reads constantly (the historical behavior), so a disabled activation
/// is equivalent to passing nothing.
class CartActivation {
  const CartActivation({
    this.cycleActivation = false,
    this.readMs = 800,
    this.idleMs = 2000,
    this.mode = DutyCycleMode.host,
    this.rereadOnCycle = true,
  });

  /// Whether the duty cycle is active. When false, inventory runs continuously.
  final bool cycleActivation;

  /// Read-window length in milliseconds (the reader is inventorying).
  final int readMs;

  /// Idle-window length in milliseconds (the reader is paused between reads).
  final int idleMs;

  /// Which native implementation drives the cycle.
  final DutyCycleMode mode;

  /// When true, the duplicate-suppression seen-set is cleared at the start of
  /// each read window, so a tag still physically present is reported again on
  /// every read window (not just once for the whole run). When false, dedup
  /// persists across the entire inventory run — a tag seen in one window stays
  /// suppressed in later windows. Only meaningful when [preventDuplicates] is
  /// on (native side) and the duty cycle is active; ignored for continuous read.
  final bool rereadOnCycle;

  /// A disabled activation — reads continuously.
  static const CartActivation disabled =
      CartActivation(cycleActivation: false);

  /// Whether this activation should actually duty-cycle. Guards against
  /// degenerate values (non-positive windows collapse to continuous read).
  bool get isActive => cycleActivation && readMs > 0 && idleMs > 0;

  CartActivation copyWith({
    bool? cycleActivation,
    int? readMs,
    int? idleMs,
    DutyCycleMode? mode,
    bool? rereadOnCycle,
  }) {
    return CartActivation(
      cycleActivation: cycleActivation ?? this.cycleActivation,
      readMs: readMs ?? this.readMs,
      idleMs: idleMs ?? this.idleMs,
      mode: mode ?? this.mode,
      rereadOnCycle: rereadOnCycle ?? this.rereadOnCycle,
    );
  }

  /// Payload sent as `startInventory` arguments over the platform channel.
  Map<String, dynamic> toChannelMap() => {
        'cycleActivation': cycleActivation,
        'readMs': readMs,
        'idleMs': idleMs,
        'mode': mode.id,
        'rereadOnCycle': rereadOnCycle,
      };

  factory CartActivation.fromJson(Map<String, dynamic> json) {
    return CartActivation(
      cycleActivation: json['cycle_activation'] as bool? ??
          json['cycleActivation'] as bool? ??
          json['enabled'] as bool? ??
          false,
      readMs: (json['read_ms'] as num?)?.toInt() ??
          (json['readMs'] as num?)?.toInt() ??
          800,
      idleMs: (json['idle_ms'] as num?)?.toInt() ??
          (json['idleMs'] as num?)?.toInt() ??
          2000,
      mode: DutyCycleMode.fromId(json['mode'] as String?),
      rereadOnCycle: json['reread_on_cycle'] as bool? ??
          json['rereadOnCycle'] as bool? ??
          true,
    );
  }

  Map<String, dynamic> toJson() => {
        'cycle_activation': cycleActivation,
        'read_ms': readMs,
        'idle_ms': idleMs,
        'mode': mode.id,
        'reread_on_cycle': rereadOnCycle,
      };

  @override
  bool operator ==(Object other) =>
      other is CartActivation &&
      other.cycleActivation == cycleActivation &&
      other.readMs == readMs &&
      other.idleMs == idleMs &&
      other.mode == mode &&
      other.rereadOnCycle == rereadOnCycle;

  @override
  int get hashCode =>
      Object.hash(cycleActivation, readMs, idleMs, mode, rereadOnCycle);

  @override
  String toString() =>
      'CartActivation(cycleActivation: $cycleActivation, readMs: $readMs, '
      'idleMs: $idleMs, mode: ${mode.id}, rereadOnCycle: $rereadOnCycle)';
}
