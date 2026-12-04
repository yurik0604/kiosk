import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../../../objectbox.g.dart';
import '../../../core/database/object_box.dart';
import '../../catalog/data/catalog_repository.dart';
import '../domain/receipt_counter.dart';

final receiptNumberServiceProvider = Provider<ReceiptNumberService>((ref) {
  return ReceiptNumberService(ref.watch(objectBoxProvider));
});

/// Issues the kiosk's receipt numbers: one unbroken series per till (kiosk),
/// like a shop's cash register.
///
/// Format: `K<kioskId>-<seq>`, e.g. `K12-0000042`.
/// - `K<kioskId>` names the till. It uses the backend's kiosk id, which never
///   changes, rather than the slug, which staff can rename.
/// - `<seq>` counts up by one per sale and never restarts (no daily reset).
///   It is zero-padded to [seqDigits] so numbers sort and print evenly; past
///   9,999,999 it simply grows a digit and stays unique.
/// - No date in the number: the receipt prints the date separately.
/// - At most 15 characters for kiosk ids of up to 6 digits, so the number fits
///   an ERP document reference field (OTECH's `doc_asm` holds 15).
///
/// The counter is stored on the device ([ReceiptCounter]) and read, bumped and
/// saved in one ObjectBox write transaction, so it survives restarts and
/// crashes and never hands out the same number twice — no network needed.
///
/// A wiped or replaced device starts with no counter: [ensureAbove] raises it
/// to the backend's last count for the kiosk when the kiosk loads, so the
/// series continues instead of starting again at 1.
class ReceiptNumberService {
  ReceiptNumberService(this._box);

  final ObjectBox _box;
  static final _log = Logger();

  /// Width of the zero-padded sequence part.
  static const seqDigits = 7;

  /// Reserves and returns the next receipt number of [kioskId]'s till.
  String next({required int kioskId}) {
    if (kioskId <= 0) {
      _log.w('Receipt number issued without a kiosk id — using till K0');
    }
    final till = kioskId > 0 ? kioskId : 0;

    final seq = _box.store.runInTransaction(TxMode.write, () {
      final row = _counter(till)..value += 1;
      _box.receiptCounters.put(row);
      return row.value;
    });

    return format(kioskId: till, seq: seq);
  }

  /// Makes sure [kioskId]'s next number is above [seq] — the highest count the
  /// backend already holds. Never lowers the counter. Returns whether it moved.
  bool ensureAbove({required int kioskId, required int seq}) {
    if (kioskId <= 0 || seq <= 0) return false;
    final raised = _box.store.runInTransaction(TxMode.write, () {
      final row = _counter(kioskId);
      if (row.value >= seq) return false;
      _box.receiptCounters.put(row..value = seq);
      return true;
    });
    if (raised) {
      _log.w('Receipt counter of K$kioskId raised to $seq from the backend');
    }
    return raised;
  }

  /// [kioskId]'s counter row (a new one at 0 if it has none yet). Call inside
  /// a write transaction.
  ReceiptCounter _counter(int kioskId) {
    final query = _box.receiptCounters
        .query(ReceiptCounter_.scope.equals(scopeFor(kioskId)))
        .build();
    try {
      return query.findFirst() ?? ReceiptCounter(scope: scopeFor(kioskId));
    } finally {
      query.close();
    }
  }

  /// The counter row's key for [kioskId]'s till.
  static String scopeFor(int kioskId) => 'till-$kioskId';

  /// The printed form of [seq] in [kioskId]'s series.
  static String format({required int kioskId, required int seq}) =>
      'K$kioskId-${seq.toString().padLeft(seqDigits, '0')}';
}
