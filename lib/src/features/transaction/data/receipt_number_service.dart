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
  String next({required String kioskSlug, required DateTime now}) =>
      reserve(kioskSlug: kioskSlug, now: now).number;

  /// Like [next], also returning the reserved per-day [seq] (used to derive the
  /// compact ERP sale reference from the same counter).
  ({String number, int seq}) reserve({
    required String kioskSlug,
    required DateTime now,
  }) {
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
    return (number: '$slug-$datePart-$seqPart', seq: seq);
  }

  /// The compact ERP sale reference for [prefix] on [now]'s day with per-day
  /// sequence [seq]: `<prefix><yyMMdd><seq:6>` — e.g. `K05` + `260802` +
  /// `000042` = `K05260802000042` (15 chars with a 3-char prefix).
  static String erpReference({
    required String prefix,
    required DateTime now,
    required int seq,
  }) {
    final yymmdd = _yyyymmdd(now).substring(2);
    return '$prefix$yymmdd${seq.toString().padLeft(6, '0')}';
  }

  static String _yyyymmdd(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y$m$day';
  }
}
