import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_version.dart';
import '../../auth/data/auth_controller.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../../checkout/domain/payment_method.dart';
import '../../erp/data/erp_catalog_source.dart';
import '../../erp/data/erp_item_code_resolver.dart';
import '../../erp/data/erp_providers.dart';
import '../../group/data/group_controller.dart';
import '../../group/domain/display_currency.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../member/data/current_shopper_controller.dart';
import '../../session/data/session_controller.dart';
import '../domain/transaction_enums.dart';
import '../domain/txn_record.dart';
import '../domain/txn_snapshot.dart';
import 'sale_sync_providers.dart';
import 'transaction_recorder.dart';
import 'transaction_repository.dart';

final checkoutTransactionControllerProvider =
    Provider<CheckoutTransactionController>((ref) {
      return CheckoutTransactionController(ref);
    });

/// Bridges the live checkout state (session, shopper, kiosk, group, auth) to the
/// pure [TransactionRecorder]. Assembles snapshots from Riverpod providers at
/// the moment each lifecycle event fires, so the persisted record reflects
/// exactly what was on screen.
///
/// Holds the in-flight transaction's [_activeUuid] between [begin] and
/// [finalize]/[markFailed]. One kiosk serves one shopper at a time, so a single
/// active handle is sufficient.
class CheckoutTransactionController {
  CheckoutTransactionController(this._ref);

  final Ref _ref;

  String? _activeUuid;

  /// The uuid of the transaction currently being recorded, if any.
  String? get activeUuid => _activeUuid;

  /// The kiosk receipt number of the active transaction, once its payment is
  /// approved (null before: numbers are issued at approval).
  String? get activeReceiptNumber {
    final number = _activeRecord?.receiptNumber;
    return number == null || number.isEmpty ? null : number;
  }

  /// How to refer to the active transaction: its receipt number, or before
  /// approval a short form of its terminal reference.
  String? get activeReference => _activeRecord?.displayReference;

  TxnRecord? get _activeRecord {
    final uuid = _activeUuid;
    if (uuid == null) return null;
    return _ref.read(transactionRepositoryProvider).findByUuid(uuid);
  }

  TransactionRecorder get _recorder => _ref.read(transactionRecorderProvider);

  /// Write-ahead: persist a `pending` record the moment payment starts. Safe to
  /// call once per payment attempt; returns the uuid (also stored as active).
  String begin() {
    final now = DateTime.now();
    final session = _ref.read(sessionControllerProvider);

    final uuid = _recorder.begin(
      context: _buildContext(),
      lines: _buildLines(),
      totals: _buildTotals(),
      sessionStartedAt: session.startedAt ?? now,
      now: now,
    );
    _activeUuid = uuid;
    return uuid;
  }

  /// Records the approved terminal result and advances to `approved`.
  ///
  /// [method] is the app-chosen payment method; [terminalResponse] is the raw
  /// response object from the external terminal SDK (stored verbatim). For the
  /// current simulator this is a small map wrapping the SIM transaction id.
  void markApproved({
    required PaymentMethod method,
    required double amount,
    required Map<String, dynamic> terminalResponse,
    String? currencyCode,
  }) {
    final uuid = _activeUuid;
    if (uuid == null) return;
    _recorder.markApproved(
      uuid: uuid,
      now: DateTime.now(),
      payments: [
        TxnPaymentSnapshot(
          method: _mapMethod(method),
          amount: amount,
          currencyCode: currencyCode ?? _currencyCode(),
          approved: true,
          paymentSequence: 0,
          terminalResponseJson: jsonEncode(terminalResponse),
        ),
      ],
      // The sale report is queued for the backend atomically with the
      // approval; the backend posts it to the group's ERP, if it has one.
      erpExpected: _ref.read(saleSettingsProvider).erp,
    );
  }

  /// Finalizes the active transaction after receipt delivery: `completed` +
  /// outbox enqueue. Clears the active handle. Returns the record.
  TxnRecord? finalize({
    required TxnReceiptDelivery delivery,
    required bool exchangeSlipPrinted,
    String? smsPhone,
  }) {
    final uuid = _activeUuid;
    if (uuid == null) return null;
    final record = _recorder.finalize(
      uuid: uuid,
      now: DateTime.now(),
      receipt: TxnReceiptSnapshot(
        delivery: delivery,
        exchangeSlipPrinted: exchangeSlipPrinted,
        smsPhone: smsPhone,
      ),
    );
    _activeUuid = null;
    // Deliver the final report now (receipt delivery, SMS phone) rather than
    // on the worker's next pass.
    unawaited(_ref.read(saleSyncServiceProvider).syncNow(uuid));
    return record;
  }

  /// Records a declined/errored attempt and clears the active handle.
  void markFailed(String reason) {
    final uuid = _activeUuid;
    if (uuid == null) return;
    _recorder.markFailed(uuid: uuid, reason: reason, now: DateTime.now());
    _activeUuid = null;
  }

  /// The payment outcome couldn't be verified with the terminal: park the
  /// record for staff (the shopper is told not to pay again) and release the
  /// active handle.
  void markReviewRequired(String reason) {
    final uuid = _activeUuid;
    if (uuid == null) return;
    _recorder.markReviewRequired(
      uuid: uuid,
      reason: 'Payment outcome unknown during checkout ($reason). Check the '
          'terminal for reference $uuid before the shopper pays again.',
      now: DateTime.now(),
    );
    _activeUuid = null;
  }

  /// Drops the active handle without recording an outcome (e.g. the shopper
  /// backed out before a terminal result). The `pending` row remains for audit.
  void discardActive() {
    _activeUuid = null;
  }

  // --- Snapshot assembly ----------------------------------------------------

  TxnContextSnapshot _buildContext() {
    final kiosk = _ref.read(kioskControllerProvider).kiosk;
    final group = _ref.read(groupControllerProvider).group;
    final shopper = _ref.read(currentShopperProvider);
    final session = _ref.read(sessionControllerProvider);
    final user = _ref.read(authControllerProvider).user;
    final member = shopper.member;

    final phone = shopper.effectivePhone;
    final PhoneCaptureSource phoneSource;
    if (phone == null) {
      phoneSource = PhoneCaptureSource.none;
    } else if (shopper.phone != null && shopper.phone!.trim().isNotEmpty) {
      phoneSource = PhoneCaptureSource.enteredForReceipt;
    } else {
      phoneSource = PhoneCaptureSource.memberOnFile;
    }

    return TxnContextSnapshot(
      kioskId: kiosk?.id ?? 0,
      kioskSlug: kiosk?.slug ?? '',
      kioskName: kiosk?.name ?? '',
      storeLocationId: kiosk?.location?.id,
      storeLocationLabel: kiosk?.location?.label,
      groupId: group?.id ?? kiosk?.group?.id,
      tenantId: group?.tenantId ?? user?.tenantId,
      tenantSlug: user?.tenantSlug,
      operatorUserId: user?.id.toString(),
      currencyCode: _currencyCode(),
      appVersion: _ref.read(appVersionProvider).value?.full,
      memberId: member?.id,
      memberFullName: member?.fullName,
      memberTier: member?.tier,
      memberDiscountPct: session.memberDiscountPct,
      shopperPhone: phone,
      // A phone captured for this purchase implies consent to use it for the
      // receipt; treat presence as consent for now (Phase 2 can make this an
      // explicit prompt).
      piiConsent: phone != null,
      phoneCaptureSource: phoneSource,
    );
  }

  /// Cart lines as snapshots. When the group has an ERP, each line's ERP codes
  /// are resolved from the catalog here (the pre-flight already proved they
  /// resolve) and frozen with the line.
  List<TxnLineSnapshot> _buildLines() {
    final session = _ref.read(sessionControllerProvider);
    final resolver = _ref.read(saleSettingsProvider).resolver;
    return session.items
        .map((cartItem) {
          final item = cartItem.item;
          final variantParts = <String>[
            if (item.size.isNotEmpty) item.size,
            if (item.color.isNotEmpty) item.color,
          ];
          return TxnLineSnapshot(
            epc: cartItem.epc,
            barcode: item.barcode,
            catalogId: item.catalogId,
            productName: item.name,
            model: item.model,
            variantLabel: variantParts.join(' · '),
            attrsJson: item.attrsJson,
            erpCodes: _codesFor(resolver, item.toErpSource()),
            quantity: 1,
            unitPrice: item.price,
            lineDiscount: session.memberSavingsFor(cartItem),
            lineTax: 0,
            lineTotal: session.effectivePriceFor(cartItem),
          );
        })
        .toList(growable: false);
  }

  static TxnLineErpCodes? _codesFor(
    ErpItemCodeResolver? resolver,
    ErpItemSource source,
  ) {
    final codes = resolver?.resolve(source).codes;
    if (codes == null) return null;
    return TxnLineErpCodes(
      itemCode: codes.itemCode,
      colorCode: codes.colorCode,
      colorDesc: codes.colorDesc,
      sizeCode: codes.sizeCode,
      sizeDesc: codes.sizeDesc,
    );
  }

  TxnTotalsSnapshot _buildTotals() {
    final session = _ref.read(sessionControllerProvider);
    return TxnTotalsSnapshot(
      subtotal: session.subtotalBeforeMemberDiscount,
      memberDiscountAmount: session.memberDiscountAmount,
      taxTotal: 0,
      grandTotal: session.total,
    );
  }

  String _currencyCode() {
    final group = _ref.read(groupControllerProvider).group;
    return (group?.settings.displayCurrency ?? DisplayCurrency.ils).code;
  }

  TxnPaymentMethod _mapMethod(PaymentMethod method) => method.txnMethod;
}
