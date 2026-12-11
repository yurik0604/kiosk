import 'payment_plan.dart';
import 'payment_transaction.dart';

/// What a payment-terminal SDK can do beyond charging. These are fixed facts
/// about the terminal model / SDK, declared by its adapter — not a store
/// setting — and they decide how an unknown payment outcome is resolved.
class TerminalCapabilities {
  const TerminalCapabilities({
    this.canLookup = false,
    this.canVoid = false,
    this.canSplitPayments = false,
  });

  /// A charge with no recovery features: unknown outcomes always go to staff.
  static const TerminalCapabilities none = TerminalCapabilities();

  /// The terminal can report the outcome of a past charge by its merchant
  /// reference (e.g. a "last transaction" / "transaction status" query).
  final bool canLookup;

  /// The terminal can void (reverse) an approved charge by its reference.
  final bool canVoid;

  /// The terminal can split a charge into payments ([PaymentPlan]: Israeli
  /// interest-free installments and credit payments). Without it the kiosk
  /// never offers a split, whatever the store's setting.
  final bool canSplitPayments;
}

/// Outcome of asking the terminal what happened to a charge.
enum TerminalLookupStatus {
  /// The card was charged. [TerminalLookupResult.terminalResponse] holds the
  /// approval data.
  approved,

  /// The charge was declined or cancelled — no money moved.
  declined,

  /// The terminal has no charge with this reference — no money moved.
  notFound,

  /// The terminal couldn't be asked (offline, busy, error). Outcome still
  /// unknown.
  unavailable,
}

class TerminalLookupResult {
  const TerminalLookupResult(
    this.status, {
    this.terminalResponse,
    this.message,
  });

  const TerminalLookupResult.unavailable([String? message])
    : this(TerminalLookupStatus.unavailable, message: message);

  final TerminalLookupStatus status;

  /// The approval data (same canonical keys as a live approval) when
  /// [status] is approved.
  final Map<String, dynamic>? terminalResponse;

  final String? message;

  /// True when the result is definitive (we know whether money moved).
  bool get isKnown => status != TerminalLookupStatus.unavailable;
}

/// The vendor's required settings aren't all there (e.g. the terminal hasn't
/// been paired yet). Thrown by an adapter's builder; the kiosk then offers no
/// card payment until they are.
class PaymentSettingsMissing implements Exception {
  const PaymentSettingsMissing(this.names);

  /// The missing setting names (never values).
  final List<String> names;

  @override
  String toString() => 'payment settings missing: ${names.join(', ')}';
}

/// Whether a payment terminal answers (see [PaymentTerminal.checkHealth]).
enum TerminalHealth {
  /// The terminal answered.
  online,

  /// The terminal didn't answer (off, unplugged, wrong address, rejected key).
  offline,
}

/// Seam over an external EMV payment terminal SDK.
///
/// Every charge carries a merchant [reference] (the kiosk transaction id) so
/// the outcome can be looked up — and the charge voided — if the kiosk loses
/// track of it (crash, dropped connection). Adapters that can't do that report
/// it in [capabilities]; the kiosk then sends those cases to staff instead of
/// guessing.
///
/// Status contract for [charge]: emit `declined` or `error` ONLY when certain
/// no money moved. When the result can't be known (connection lost after the
/// card was presented, SDK timeout, …) emit `outcomeUnknown`; a stream that
/// errors or ends without a final status is treated the same way.
abstract interface class PaymentTerminal {
  TerminalCapabilities get capabilities;

  /// Prepares the terminal once it is selected for this kiosk (connects,
  /// checks it's ready, applies settings). Never throws: a terminal that isn't
  /// reachable yet reports it on the first charge.
  Future<void> initialize();

  /// Releases what [initialize] set up; the adapter is not used afterwards.
  Future<void> dispose();

  /// Whether the terminal answers right now, for the staff status indicator.
  /// Cheap and safe to call during a charge (never queued behind it); never
  /// throws — an unreachable terminal is [TerminalHealth.offline].
  Future<TerminalHealth> checkHealth();

  /// Charges [amount] under the merchant [reference], split as [plan]. A split
  /// [plan] is only passed when [TerminalCapabilities.canSplitPayments].
  Stream<PaymentTransaction> charge(
    double amount, {
    required String reference,
    PaymentPlan plan = PaymentPlan.single,
  });

  Future<void> cancel();

  /// The outcome of the charge with [reference]. Only call when
  /// [TerminalCapabilities.canLookup]; otherwise throws [UnsupportedError].
  Future<TerminalLookupResult> lookup(String reference);

  /// Voids the approved charge with [reference]; true when the terminal
  /// confirms the reversal. Only call when [TerminalCapabilities.canVoid];
  /// otherwise throws [UnsupportedError].
  Future<bool> voidCharge(String reference);
}
