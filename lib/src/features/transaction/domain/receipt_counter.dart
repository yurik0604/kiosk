import 'package:objectbox/objectbox.dart';

/// A persistent, per-scope monotonic counter backing human-readable receipt
/// numbers. One row per [scope] (e.g. `kiosk5-20260802`), holding the last
/// issued [value]. Kept as its own entity so incrementing is a single
/// transactional read-modify-write, independent of the transaction records.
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
