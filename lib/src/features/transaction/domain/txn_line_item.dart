import 'package:objectbox/objectbox.dart';

import 'txn_record.dart';

/// One purchased line of a [TxnRecord] — a snapshot of a cart line at checkout.
///
/// Mirrors the session `CartItem` (one physical RFID tag → one line). All
/// product fields are copied by value so the record survives catalog re-syncs.
/// [epc] is indexed to support "restore/lookup by tag".
@Entity()
class TxnLineItem {
  @Id()
  int id;

  /// Source RFID EPC when the line was added by a tag read; null for manually
  /// added lines (bag picker, simulate-scan). Indexed for lookup-by-EPC.
  @Index()
  String? epc;

  /// Decoded GTIN/barcode used to match the catalog at scan time.
  @Index()
  String barcode;

  /// Server-side catalog id of the matched product (for reference/analytics).
  int catalogId;

  String productName;
  String model;

  /// Human-readable variant label (e.g. "M · Black"), snapshotted from attrs.
  String variantLabel;

  /// Free-form product attributes at time of sale (JSON), snapshotted.
  String attrsJson;

  // ERP codes resolved from the catalog at checkout (with the field map the
  // backend publishes in `sale_settings`) and frozen with the line, so every
  // report of the sale carries the same codes. Empty when the group has no ERP.
  String erpItemCode;
  String erpColorCode;
  String erpColorDesc;
  String erpSizeCode;
  String erpSizeDesc;

  int quantity;
  double unitPrice;
  double lineDiscount;
  double lineTax;
  double lineTotal;

  final record = ToOne<TxnRecord>();

  TxnLineItem({
    this.id = 0,
    this.epc,
    this.barcode = '',
    this.catalogId = 0,
    this.productName = '',
    this.model = '',
    this.variantLabel = '',
    this.attrsJson = '{}',
    this.erpItemCode = '',
    this.erpColorCode = '',
    this.erpColorDesc = '',
    this.erpSizeCode = '',
    this.erpSizeDesc = '',
    this.quantity = 1,
    this.unitPrice = 0,
    this.lineDiscount = 0,
    this.lineTax = 0,
    this.lineTotal = 0,
  });
}
