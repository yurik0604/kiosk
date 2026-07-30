/// Gen2 singulation controls: **session** and **target**, sent to the reader as
/// an LLRP `C1G2SingulationControl` inside the all-antennas inventory command.
///
/// ## Why the kiosk cares
///
/// With several **overlapping** antennas covering one cart/bucket, a tag read by
/// one antenna flips its Gen2 *inventoried* flag to **B** and goes quiet — so the
/// other antennas never re-report it and appear "inactive". Two knobs keep every
/// antenna reporting the same tag:
///
///  - **Session** (S0–S3): how long the B flag persists. **S0** reverts B→A
///    immediately, so a tag read by antenna 1 answers antennas 2/3 on the very
///    next round — the right default for a small cart with overlapping antennas.
///  - **Target** (dual/single): *dual* lets the reader continuously ping-pong the
///    A/B flag itself (re-reading tags), *single* reads each once per persistence
///    window. Dual is the cart default.
///
/// Session/target are honored only by readers that accept the LLRP singulation
/// control; the Sensormatic IDX-4000 driver falls back to the reader's own
/// web-UI session config if it rejects the parameter.
enum SingulationTarget {
  /// Reader-managed A↔B ping-pong (state-unaware). Re-reads tags continuously.
  dual,

  /// Read each tag once per session persistence window (single target).
  single;

  /// Wire id used in the backend JSON and native channel payload.
  String get id => name; // 'dual' | 'single'

  static SingulationTarget fromId(String? id) =>
      id == 'single' ? SingulationTarget.single : SingulationTarget.dual;
}

class SingulationSettings {
  const SingulationSettings({
    this.session = defaultSession,
    this.target = SingulationTarget.dual,
    this.tagPopulation,
  });

  /// Gen2 session 0..3 (S0..S3). Clamped on parse.
  final int session;

  /// Dual (reader-managed re-reads) vs single target.
  final SingulationTarget target;

  /// Estimated simultaneous tag population, used by the reader to pick its Q.
  /// Null ⇒ omit (reader chooses).
  final int? tagPopulation;

  /// S0: fastest B→A revert — the cart default so overlapping antennas all
  /// keep reporting a tag.
  static const int defaultSession = 0;

  /// Sensible default for a checkout cart: S0 + dual target.
  static const SingulationSettings cartDefault = SingulationSettings();

  SingulationSettings copyWith({
    int? session,
    SingulationTarget? target,
    int? tagPopulation,
  }) {
    return SingulationSettings(
      session: session ?? this.session,
      target: target ?? this.target,
      tagPopulation: tagPopulation ?? this.tagPopulation,
    );
  }

  factory SingulationSettings.fromJson(Map<String, dynamic> json) {
    return SingulationSettings(
      session: ((json['session'] as num?)?.toInt() ?? defaultSession)
          .clamp(0, 3),
      target: SingulationTarget.fromId(json['target'] as String?),
      tagPopulation: (json['tag_population'] as num?)?.toInt(),
    );
  }

  /// Backend JSON shape (snake_case). Omits null optional fields.
  Map<String, dynamic> toJson() => {
        'session': session,
        'target': target.id,
        if (tagPopulation != null) 'tag_population': tagPopulation,
      };

  /// Native channel shape (camelCase), matching the Kotlin parser keys.
  Map<String, dynamic> toChannelMap() => {
        'session': session,
        'target': target.id,
        if (tagPopulation != null) 'tagPopulation': tagPopulation,
      };

  @override
  bool operator ==(Object other) =>
      other is SingulationSettings &&
      other.session == session &&
      other.target == target &&
      other.tagPopulation == tagPopulation;

  @override
  int get hashCode => Object.hash(session, target, tagPopulation);

  @override
  String toString() =>
      'SingulationSettings(S$session, ${target.id}, pop=$tagPopulation)';
}
