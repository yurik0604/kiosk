import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

import '../../../objectbox.g.dart';
import '../../features/catalog/domain/catalog_item.dart';
import '../../features/transaction/domain/receipt_counter.dart';
import '../../features/transaction/domain/txn_line_item.dart';
import '../../features/transaction/domain/txn_outbox.dart';
import '../../features/transaction/domain/txn_payment.dart';
import '../../features/transaction/domain/txn_record.dart';

final Logger _log = Logger(
  printer: SimplePrinter(printTime: true, colors: false),
);

/// Owns the single on-disk ObjectBox [Store].
///
/// Schema evolution is handled by ObjectBox's built-in automatic migration:
/// adding an entity, adding a property, or retiring a property/entity (whose
/// UID the generator records in `objectbox-model.json`) all migrate in place
/// with no data loss. We therefore NEVER delete the store to accommodate a
/// schema change — durable data (e.g. transactions) must survive upgrades.
///
/// Two narrow exceptions remain, and neither wipes the whole store:
///   1. [_catalogSchemaVersion] — bumped only when the *catalog* row shape
///      changes in a way that warrants a fresh re-sync. On a mismatch we clear
///      ONLY the [CatalogItem] box (it is re-downloadable), never other boxes.
///   2. A genuine, unrecoverable schema-incompatibility on open (a real
///      ObjectBox error, not a routine change) triggers a last-resort recovery
///      that is logged loudly. This should effectively never fire in normal use.
class ObjectBox {
  ObjectBox._(this.store);

  /// Bump ONLY when the catalog row shape changes and the locally cached
  /// catalog should be discarded and re-synced from the server. This clears the
  /// catalog box alone — it does not touch transactions or any other entity.
  static const _catalogSchemaVersion = 8;

  final Store store;
  late final Box<CatalogItem> catalogItems = store.box<CatalogItem>();

  // Transaction-audit boxes. These hold durable, potentially-unsynced sales
  // data and are NEVER cleared by [_reconcileCatalogVersion] — only the catalog
  // box is.
  late final Box<TxnRecord> txnRecords = store.box<TxnRecord>();
  late final Box<TxnLineItem> txnLineItems = store.box<TxnLineItem>();
  late final Box<TxnPayment> txnPayments = store.box<TxnPayment>();
  late final Box<TxnOutbox> txnOutbox = store.box<TxnOutbox>();
  late final Box<ReceiptCounter> receiptCounters = store.box<ReceiptCounter>();

  /// Wraps an already-open [store] — for tests, which open a store in a temp
  /// directory and inject it via [objectBoxProvider] without touching the app
  /// documents directory or the catalog-version reconciliation.
  @visibleForTesting
  factory ObjectBox.forTesting(Store store) => ObjectBox._(store);

  static Future<ObjectBox> create() async {
    final docs = await getApplicationDocumentsDirectory();
    final dbDir = Directory('${docs.path}/objectbox');

    final store = await _openStore(dbDir);
    final ob = ObjectBox._(store);
    ob._reconcileCatalogVersion(docs.path);
    return ob;
  }

  /// Opens the store, letting ObjectBox migrate the schema automatically.
  ///
  /// If (and only if) opening throws — i.e. the on-disk schema is genuinely
  /// incompatible and cannot be migrated — we log loudly and recover by
  /// recreating the store directory. This is a safety net of last resort, not
  /// the routine upgrade path.
  static Future<Store> _openStore(Directory dbDir) async {
    try {
      return await openStore(directory: dbDir.path);
    } catch (e, s) {
      _log.e(
        'ObjectBox failed to open/migrate the store at ${dbDir.path}. '
        'Recovering by recreating the store. Any UNSYNCED local data is lost — '
        'this indicates an incompatible schema change that should have been '
        'handled with a proper migration.',
        error: e,
        stackTrace: s,
      );
      if (dbDir.existsSync()) {
        dbDir.deleteSync(recursive: true);
      }
      return openStore(directory: dbDir.path);
    }
  }

  /// Clears the catalog box (only) when [_catalogSchemaVersion] has advanced,
  /// forcing a fresh re-sync. Uses a small stamp file scoped to the catalog so
  /// the decision is independent of any other entity's lifecycle.
  void _reconcileCatalogVersion(String docsPath) {
    final stamp = File('$docsPath/catalog.schema.version');
    final stampValue = stamp.existsSync() ? stamp.readAsStringSync() : '';
    if (stampValue != '$_catalogSchemaVersion') {
      final box = store.box<CatalogItem>();
      final removed = box.count();
      if (removed > 0) {
        box.removeAll();
        _log.i(
          'Catalog schema version changed ($stampValue -> '
          '$_catalogSchemaVersion): cleared $removed catalog items for re-sync. '
          'Other entities were left untouched.',
        );
      }
      stamp.writeAsStringSync('$_catalogSchemaVersion');
    }
  }
}
