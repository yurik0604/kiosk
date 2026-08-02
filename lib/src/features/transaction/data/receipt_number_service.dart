import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../objectbox.g.dart';
import '../../../core/database/object_box.dart';
import '../../catalog/data/catalog_repository.dart';
import '../domain/receipt_counter.dart';

final receiptNumberServiceProvider = Provider<ReceiptNumberService>((ref) {
  return ReceiptNumberService(ref.watch(objectBoxProvider));
});

/// Issues human-readable, locally-unique, monotonic receipt numbers of the form
/// `<kioskSlug>-<yyyymmdd>-<seq>` (e.g. `kiosk5-20260802-000042`).
///
/// The per-day sequence is backed by a persistent [ReceiptCounter] row, so
/// numbers survive restarts and never collide within a kiosk. The whole
/// read-modify-write runs inside a single ObjectBox write transaction, making
/// concurrent issuance safe.
///
/// Note: uniqueness is guaranteed *per kiosk* (the slug is part of the number);
/// global uniqueness across kiosks/offline is provided by the transaction UUID,
/// not the receipt number.
class ReceiptNumberService {
  ReceiptNumberService(this._box);

  final ObjectBox _box;

  /// Reserves and returns the next receipt number for [kioskSlug] on the day of
  /// [now]. Pass [now] explicitly so callers/tests control the date boundary.
  String next({required String kioskSlug, required DateTime now}) {
    final slug = kioskSlug.trim().isEmpty ? 'kiosk' : kioskSlug.trim();
    final datePart = _yyyymmdd(now);
    final scope = '$slug-$datePart';

    final seq = _box.store.runInTransaction(TxMode.write, () {
      final counterBox = _box.receiptCounters;
      final existing = counterBox
          .query(ReceiptCounter_.scope.equals(scope))
          .build();
      ReceiptCounter? row;
      try {
        row = existing.findFirst();
      } finally {
        existing.close();
      }
      row ??= ReceiptCounter(scope: scope, value: 0);
      row.value += 1;
      counterBox.put(row);
      return row.value;
    });

    final seqPart = seq.toString().padLeft(6, '0');
    return '$slug-$datePart-$seqPart';
  }

  static String _yyyymmdd(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y$m$day';
  }
}
