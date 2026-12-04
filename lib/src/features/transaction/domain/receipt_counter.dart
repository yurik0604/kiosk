import 'package:objectbox/objectbox.dart';

/// A persistent, per-scope monotonic counter backing human-readable receipt
/// numbers. One row per [scope] (a till, e.g. `till-12`), holding the last
/// issued [value]. Rows of the old per-day scopes (`kiosk5-20260802`) are left
/// as they are and no longer used. Kept as its own entity so incrementing is a
/// single transactional read-modify-write, independent of the transaction
/// records.
@Entity()
class ReceiptCounter {
  @Id()
  int id;

  @Index()
  @Unique()
  String scope;

  int value;

  ReceiptCounter({
    this.id = 0,
    required this.scope,
    this.value = 0,
  });
}
