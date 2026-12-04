import 'package:objectbox/objectbox.dart';

import '../../erp/domain/erp_sync_status.dart';
import 'transaction_enums.dart';
import 'txn_line_item.dart';
import 'txn_payment.dart';

/// The header of a kiosk purchase transaction — the durable, auditable record
/// of one shopping session that reached checkout.
///
/// This is the "restore any operation" anchor: indexed by [uuid] (the stable,
/// client-generated idempotency key used across local → BE → ERP), by the
/// human-readable [receiptNumber], by [shopperPhone], and — via the child
/// [items] — by EPC. Money, timing, identity, and receipt context are all
/// snapshotted here at completion so the record is self-contained and does not
/// depend on the (mutable) catalog or session state to be reconstructed later.
///
/// ObjectBox has no native enum/DateTime-as-int support beyond `@Property`, and
/// no Map support, so enums are stored as `int` with `@Transient` typed
/// accessors (mirroring the `CatalogItem.attrsJson` idiom used elsewhere).
@Entity()
class TxnRecord {
  @Id()
  int id;

  // --- Identity -------------------------------------------------------------

  /// Client-generated UUID. The stable idempotency key: the same value is used
  /// when syncing to the BE and the ERP, so at-least-once delivery is safe.
  @Index()
  @Unique()
  String uuid;

  /// The kiosk's receipt number printed on the slip and used for customer
  /// lookup (e.g. `K12-0000042`; see `ReceiptNumberService`). Empty until the
  /// payment is approved — a declined or cancelled attempt never gets one.
  @Index()
  String receiptNumber;

  /// Optional separate invoice/fiscal number, if the deployment issues one.
  String? invoiceNumber;

  // --- Kiosk / store / tenant context (snapshot) ----------------------------

  int kioskId;
  String kioskSlug;
  String kioskName;
  int? storeLocationId;
  String? storeLocationLabel;
  int? groupId;
  int? tenantId;
  String? tenantSlug;

  /// The authenticated operator/device user id that owned this session.
  String? operatorUserId;

  // --- Timing ---------------------------------------------------------------

  @Property(type: PropertyType.date)
  DateTime sessionStartedAt;

  @Property(type: PropertyType.date)
  DateTime? sessionEndedAt;

  @Property(type: PropertyType.date)
  DateTime? approvedAt;

  @Property(type: PropertyType.date)
  DateTime? completedAt;

  @Property(type: PropertyType.date)
  DateTime createdAt;

  @Property(type: PropertyType.date)
  DateTime updatedAt;

  /// Session duration in milliseconds (end − start). Persisted (not just
  /// derived) so it survives even if either timestamp is later adjusted, and so
  /// it can be aggregated without recomputation.
  int? sessionDurationMs;

  // --- Customer -------------------------------------------------------------

  bool isAnonymous;
  String? memberId;
  String? memberFullName;
  String? memberTier;
  double memberDiscountPct;

  /// Shopper phone (clear text — required for receipt reprint / SMS / ERP push).
  /// Field-level encryption is a Phase-2 hardening option.
  @Index()
  String? shopperPhone;

  bool piiConsent;

  /// Backing int for [phoneCaptureSource].
  int phoneCaptureSourceIndex;

  // --- Money ----------------------------------------------------------------

  String currencyCode;
  double subtotal;
  double memberDiscountAmount;
  double taxTotal;
  double grandTotal;

  /// Sum of tender amounts actually captured across [payments].
  double amountTendered;

  // --- State ----------------------------------------------------------------

  /// Backing int for [status].
  int statusIndex;
  String? statusReason;

  // --- Receipt --------------------------------------------------------------

  /// Backing int for [receiptDelivery].
  int receiptDeliveryIndex;
  bool exchangeSlipPrinted;

  // --- Audit ----------------------------------------------------------------

  int schemaVersion;
  String? appVersion;

  // --- Payment recovery -----------------------------------------------------

  /// Merchant reference sent to the payment terminal with the charge (the
  /// record's [uuid]). Lets the outcome of an interrupted charge be looked up —
  /// and the charge voided — on the terminal. Null for records created before
  /// recovery existed.
  @Index()
  String? terminalReference;

  /// How many times recovery couldn't reach the terminal for this record
  /// (bounded; then the record goes to staff review).
  int recoveryAttempts;

  // --- ERP (as reported by the backend) -------------------------------------
  //
  // The backend posts the sale to the group's ERP; these mirror what it reports
  // back. The ERP document (invoice) number itself is stored in [invoiceNumber].

  /// Reference the backend sent to the ERP (e.g. Otech `doc_asm`).
  @Index()
  String? erpReference;

  /// Backing int for [erpStatus].
  int erpStatusIndex;

  /// The ERP's rejection reason, when the backend reports one.
  String? erpLastError;

  @Property(type: PropertyType.date)
  DateTime? erpPostedAt;

  // --- Relations ------------------------------------------------------------
  //
  // Backed by the child's `record` ToOne (@Backlink), so the parent→children
  // ToMany and each child's back-pointer stay consistent however the relation
  // is set. This makes child-side queries (e.g. lookup-by-EPC → parent record)
  // resolve reliably.

  @Backlink('record')
  final items = ToMany<TxnLineItem>();

  @Backlink('record')
  final payments = ToMany<TxnPayment>();

  TxnRecord({
    this.id = 0,
    required this.uuid,
    required this.receiptNumber,
    this.invoiceNumber,
    this.kioskId = 0,
    this.kioskSlug = '',
    this.kioskName = '',
    this.storeLocationId,
    this.storeLocationLabel,
    this.groupId,
    this.tenantId,
    this.tenantSlug,
    this.operatorUserId,
    required this.sessionStartedAt,
    this.sessionEndedAt,
    this.approvedAt,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.sessionDurationMs,
    this.isAnonymous = true,
    this.memberId,
    this.memberFullName,
    this.memberTier,
    this.memberDiscountPct = 0,
    this.shopperPhone,
    this.piiConsent = false,
    this.phoneCaptureSourceIndex = 0,
    this.currencyCode = '',
    this.subtotal = 0,
    this.memberDiscountAmount = 0,
    this.taxTotal = 0,
    this.grandTotal = 0,
    this.amountTendered = 0,
    this.statusIndex = 0,
    this.statusReason,
    this.receiptDeliveryIndex = 0,
    this.exchangeSlipPrinted = false,
    this.schemaVersion = 1,
    this.appVersion,
    this.terminalReference,
    this.recoveryAttempts = 0,
    this.erpReference,
    this.erpStatusIndex = 0,
    this.erpLastError,
    this.erpPostedAt,
  });

  // --- Typed enum accessors -------------------------------------------------

  @Transient()
  TxnStatus get status => TxnStatus.fromIndex(statusIndex);
  set status(TxnStatus v) => statusIndex = v.index;

  @Transient()
  PhoneCaptureSource get phoneCaptureSource =>
      PhoneCaptureSource.fromIndex(phoneCaptureSourceIndex);
  set phoneCaptureSource(PhoneCaptureSource v) =>
      phoneCaptureSourceIndex = v.index;

  @Transient()
  TxnReceiptDelivery get receiptDelivery =>
      TxnReceiptDelivery.fromIndex(receiptDeliveryIndex);
  set receiptDelivery(TxnReceiptDelivery v) => receiptDeliveryIndex = v.index;

  @Transient()
  ErpSyncStatus get erpStatus => ErpSyncStatus.fromIndex(erpStatusIndex);
  set erpStatus(ErpSyncStatus v) => erpStatusIndex = v.index;

  /// How staff and the shopper refer to this record: its receipt number, or —
  /// for an attempt that was never approved, so has none — the first 8
  /// characters of its uuid (the terminal reference), upper-cased.
  @Transient()
  String get displayReference => receiptNumber.isNotEmpty
      ? receiptNumber
      : uuid.substring(0, uuid.length < 8 ? uuid.length : 8).toUpperCase();

  /// The sum the tenders must reconcile against (POS balance-equation target).
  @Transient()
  double get expectedTenderTotal => grandTotal;
}
