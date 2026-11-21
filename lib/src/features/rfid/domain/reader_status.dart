/// Lifecycle states aligned with LLRP reader events and common vendor SDKs.
///
/// Transitions follow this rough order:
///   offline → connecting → connected → reading ↔ idle → disconnected → offline
/// `error` can occur from any state.
enum ReaderStatus {
  /// No transport open. Initial state and the state after fatal errors.
  offline,

  /// Transport handshake in progress (TCP connect, SDK pairing, etc.).
  connecting,

  /// Transport up and reader is responsive but not actively reading.
  connected,

  /// Inventory is running (LLRP ROSpec enabled / SDK reading).
  reading,

  /// Reader is connected but inventory has been stopped on purpose.
  idle,

  /// Graceful shutdown of the transport.
  disconnected,

  /// Last operation produced an error; see accompanying [ReaderError] message.
  error,
}

extension ReaderStatusX on ReaderStatus {
  bool get isConnected =>
      this == ReaderStatus.connected ||
      this == ReaderStatus.reading ||
      this == ReaderStatus.idle;

  bool get canStart =>
      this == ReaderStatus.connected || this == ReaderStatus.idle;

  bool get canStop => this == ReaderStatus.reading;

  /// Whether a stop must be sent to be sure the reader's RF is off when the
  /// cart releases the reader. Deliberately broader than [canStop]: a
  /// non-fatal error event replaces `reading` with `error` while the ROSpec
  /// keeps running on the reader, so gating the stop on `reading` left the
  /// antenna transmitting (solid amber RF port LED). The native stop is
  /// idempotent, so sending it while already idle is harmless.
  ///
  /// Excluded: no transport ([offline], [disconnected]) and [connecting] — a
  /// (re)connect itself hard-stops any ROSpec left on the reader.
  bool get shouldSendStop =>
      this == ReaderStatus.reading ||
      this == ReaderStatus.error ||
      this == ReaderStatus.connected ||
      this == ReaderStatus.idle;

  /// Whether the reader is in a terminal non-working state that makes the kiosk
  /// unusable for self-checkout: no transport ([offline]), a failed/crashed
  /// operation ([error]), or a shut-down transport ([disconnected]).
  ///
  /// [connecting] is deliberately excluded — it's transient, so the cart shows
  /// the normal UI while the reader comes up rather than flashing "out of
  /// service".
  bool get isOutOfService =>
      this == ReaderStatus.offline ||
      this == ReaderStatus.error ||
      this == ReaderStatus.disconnected;
}
