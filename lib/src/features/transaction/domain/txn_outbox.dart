import 'package:objectbox/objectbox.dart';

import 'transaction_enums.dart';

/// Transactional-outbox row for a not-yet-synced transaction.
///
/// Phase 1 only WRITES these (one per destination) in the same local DB
/// transaction that finalizes the [TxnRecord], guaranteeing the intent to sync
/// is persisted atomically with the sale. The Phase 2 drain worker polls
/// [status] == pending, pushes [payloadJson] to [destination], and marks the
/// row synced/failed with backoff — a textbook at-least-once outbox. Delivery is
/// idempotent on the transaction UUID embedded in [txnUuid] / [payloadJson].
@Entity()
class TxnOutbox {
  @Id()
  int id;

  /// The [TxnRecord.uuid] this row syncs. Indexed so a record's outbox rows are
  /// cheap to look up, and so the drain worker can dedupe by uuid+destination.
  @Index()
  String txnUuid;

  /// Backing int for [destination].
  int destinationIndex;

  /// Backing int for [status].
  int statusIndex;

  /// Serialized DTO to send. Built at finalize time so the payload is a stable
  /// snapshot even if the record is later mutated (e.g. a refund appended).
  String payloadJson;

  int attemptCount;

  @Property(type: PropertyType.date)
  DateTime? nextAttemptAt;

  String? lastError;

  @Property(type: PropertyType.date)
  DateTime createdAt;

  @Property(type: PropertyType.date)
  DateTime? syncedAt;

  TxnOutbox({
    this.id = 0,
    required this.txnUuid,
    this.destinationIndex = 0,
    this.statusIndex = 0,
    this.payloadJson = '{}',
    this.attemptCount = 0,
    this.nextAttemptAt,
    this.lastError,
    required this.createdAt,
    this.syncedAt,
  });

  @Transient()
  SyncDestination get destination =>
      SyncDestination.fromIndex(destinationIndex);
  set destination(SyncDestination v) => destinationIndex = v.index;

  @Transient()
  OutboxStatus get status => OutboxStatus.fromIndex(statusIndex);
  set status(OutboxStatus v) => statusIndex = v.index;
}
