import 'detacher_vendor.dart';

/// Where one paid tag stands in a detach session.
enum DetachItemStatus {
  /// Waiting for the shopper to put the item on the detacher.
  waiting,

  /// The tag was released.
  detached,

  /// The tag was released, but its "sold" mark could not be written to it.
  detachedUnmarked,

  /// The detacher read the tag but could not release it; the shopper can put
  /// the item on the detacher again.
  failed,

  /// Not a hard tag — this detacher never releases it, so the shopper is not
  /// asked to present it.
  notDetachable;

  /// The tag is off the item.
  bool get isReleased => this == detached || this == detachedUnmarked;

  /// Nothing more is expected from the shopper for this tag.
  bool get isSettled => isReleased || this == notDetachable;
}

/// One paid tag in a detach session.
class DetachItem {
  const DetachItem({required this.epc, required this.status, this.retries = 0});

  /// The tag's EPC as sent to the detacher (its current on-air value).
  final String epc;

  final DetachItemStatus status;

  /// How many extra release attempts the detacher made for this tag.
  final int retries;

  @override
  bool operator ==(Object other) =>
      other is DetachItem &&
      other.epc == epc &&
      other.status == status &&
      other.retries == retries;

  @override
  int get hashCode => Object.hash(epc, status, retries);

  @override
  String toString() => 'DetachItem($epc, ${status.name}, retries=$retries)';
}

/// The detacher's view of an open session.
class DetachSnapshot {
  const DetachSnapshot({this.items = const [], this.unexpected = const []});

  /// The paid tags, in the order they were sent.
  final List<DetachItem> items;

  /// EPCs presented to the detacher that are not paid for. Their tags are never
  /// released.
  final List<String> unexpected;

  /// Every paid hard tag is released (or there were none).
  bool get isComplete => items.every((i) => i.status.isSettled);

  /// No paid tag is a hard tag — the shopper has nothing to detach.
  bool get hasNothingToDetach =>
      items.every((i) => i.status == DetachItemStatus.notDetachable);

  @override
  String toString() => 'DetachSnapshot(items=$items, unexpected=$unexpected)';
}

/// A detacher call failed.
class DetacherException implements Exception {
  const DetacherException(
    this.message, {
    this.readerBusy = false,
    this.unreachable = false,
  });

  final String message;

  /// The detacher could not take the reader because another client (normally
  /// this kiosk) still holds it. Retrying shortly after releasing it succeeds.
  final bool readerBusy;

  /// The detacher did not answer at all (no route, refused, timed out) — e.g.
  /// the reader is still booting. Retrying later may succeed.
  final bool unreachable;

  @override
  String toString() => 'DetacherException: $message';
}

/// The outcome of [Detacher.warmUp].
enum DetacherWarmUp {
  /// Prepared: the next session starts quickly.
  ready,

  /// The detacher did not answer (e.g. the reader is still booting); worth
  /// trying again shortly.
  unreachable,

  /// The detacher answered but could not be prepared; retrying won't help.
  failed,
}

/// A hard-tag detacher, as the checkout flow uses it.
///
/// One session covers one paid sale: [open] arms the detacher with the paid
/// EPCs, [poll] reports which tags were released, and [close] ends the session.
/// Every opened session must be closed — implementations may hold shared
/// hardware (e.g. the reader) until then.
abstract interface class Detacher {
  DetacherVendor get vendor;

  /// True when this detacher drives the kiosk's reader itself, so the kiosk
  /// must release its reader connection before [open] and may reconnect only
  /// after [close].
  bool get needsReaderHandover;

  /// How long the detacher keeps working after it releases a tag (holding the
  /// pin open, then re-locking). The session must not be closed inside this
  /// window, or the detacher is left mid-cycle.
  Duration get settleAfterRelease;

  /// Arm the detacher for [epcs] (the paid tags) under the sale [reference],
  /// and return the first snapshot.
  ///
  /// Throws [DetacherException] when the detacher can't be armed.
  Future<DetachSnapshot> open({
    required String reference,
    required List<String> epcs,
  });

  /// The current state of the open session.
  ///
  /// Throws [DetacherException] when it can't be read.
  Future<DetachSnapshot> poll();

  /// End the open session and return its final state.
  ///
  /// Throws [DetacherException] when it can't be ended.
  Future<DetachSnapshot> close();

  /// Best-effort end of a session left open, e.g. by a crash mid-detach, so
  /// any hardware it holds is released. Never throws.
  Future<void> abandon();

  /// Do the detacher's slow one-time preparation now, while no shopper waits
  /// (e.g. at kiosk start), so the first sale's session starts quickly. The
  /// reader must be free when [needsReaderHandover]. Never throws.
  Future<DetacherWarmUp> warmUp();

  /// Release resources (HTTP clients, …). The instance is unusable afterwards.
  void dispose();
}
