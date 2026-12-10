import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/fade_through_switcher.dart';
import '../../../core/widgets/phone_entry_dialog.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/data/variant_fields_provider.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../../detacher/data/detach_controller.dart';
import '../../detacher/presentation/detach_items_stage.dart';
import '../../group/data/group_controller.dart';
import '../../group/domain/display_currency.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../member/data/current_shopper_controller.dart';
import '../../printer/data/printer_controller.dart';
import '../../printer/domain/receipt_document.dart';
import '../../printer/domain/receipt_language.dart';
import '../../session/data/session_controller.dart';
import '../../transaction/data/checkout_transaction_controller.dart';
import '../../transaction/domain/transaction_enums.dart';
import '../data/deactivation_controller.dart';
import '../data/payment_process_controller.dart';
import '../data/receipt_delivery_service.dart';
import '../domain/payment_method.dart';
import '../domain/payment_plan.dart';
import '../domain/payment_transaction.dart';
import '../domain/receipt_payment_mapper.dart';
import 'tag_deactivation_stage.dart';
import 'thank_you_stage.dart';
import '../../../core/widgets/button_label.dart';

Future<bool> showPaymentProcessDialog({
  required BuildContext context,
  required double amount,
  required PaymentMethod method,
  PaymentPlan plan = PaymentPlan.single,
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'payment-process',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (ctx, _, _) =>
        _PaymentProcessDialog(amount: amount, method: method, plan: plan),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
  return result ?? false;
}

class _PaymentProcessDialog extends ConsumerStatefulWidget {
  const _PaymentProcessDialog({
    required this.amount,
    required this.method,
    required this.plan,
  });

  final double amount;
  final PaymentMethod method;

  /// How the shopper chose to split the card payment.
  final PaymentPlan plan;

  @override
  ConsumerState<_PaymentProcessDialog> createState() =>
      _PaymentProcessDialogState();
}

class _PaymentProcessDialogState extends ConsumerState<_PaymentProcessDialog> {
  bool _started = false;

  /// Whether the terminal result has already been recorded for this attempt, so
  /// a rebuild that re-observes `approved` doesn't record it twice.
  bool _approvedRecorded = false;

  /// True once the sale is done and we've handed off to the tag-deactivation
  /// step. While set, the dialog renders the deactivation stage (not the payment
  /// stages) and the modal stays open so the shopper keeps the items in place
  /// until every paid tag is deactivated.
  bool _deactivating = false;

  /// True once the sale (and any tag deactivation) is done and we've handed off
  /// to the detach step — the last one. While set, the dialog renders the
  /// detach stage and stays open until the shopper has detached the paid
  /// hard-tagged items (or ends the step).
  bool _detaching = false;

  /// True once every post-sale step is done: the dialog thanks the shopper as
  /// its last stage (rather than closing and opening a separate dialog, which
  /// flashes the checkout screen between the two).
  bool _thanking = false;

  /// Whether the thank-you tells the shopper to take the items from the
  /// basket — not when they already took them to the detacher.
  bool _showTakeItems = true;

  /// The dialog has been closed (by the Finish button, its countdown or back).
  bool _finished = false;

  /// The shopper's receipt choice, kept so a failed delivery can be retried
  /// (or switched to the other delivery) with the same exchange-slip option.
  ({bool includeExchangeSlip, ReceiptDelivery delivery})? _receiptChoice;

  /// A phone prompt (SMS confirm / entry) is open over the dialog — the
  /// receipt-failed countdown pauses meanwhile.
  bool _promptOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_started && mounted) {
        _started = true;
        // Write-ahead: persist a pending transaction the instant payment starts,
        // so a crash mid-payment leaves a recoverable record.
        final reference = _beginAttempt();
        ref
            .read(paymentProcessControllerProvider.notifier)
            .chargeCard(widget.amount, reference: reference, plan: widget.plan);
      }
    });
  }

  /// How to refer to the current attempt — shown to the shopper (and staff)
  /// when the payment outcome needs attention. A short form of the terminal
  /// reference until the payment is approved, then the receipt number.
  String? _reviewReference;

  /// Write-ahead a pending record for a new charge attempt; returns the
  /// terminal merchant reference for it.
  String _beginAttempt() {
    final checkoutTxn = ref.read(checkoutTransactionControllerProvider);
    final reference = checkoutTxn.begin();
    _reviewReference = checkoutTxn.activeReference;
    return reference;
  }

  @override
  Widget build(BuildContext context) {
    final txn = ref.watch(paymentProcessControllerProvider);
    final l10n = AppLocalizations.of(context);
    final fmt = NumberFormat.simpleCurrency(
      locale: Localizations.localeOf(context).toString(),
      name: 'ILS',
    );

    ref.listen<PaymentTransaction>(paymentProcessControllerProvider, (
      prev,
      next,
    ) {
      if (prev?.status != PaymentTransactionStatus.approved &&
          next.status == PaymentTransactionStatus.approved) {
        HapticFeedback.mediumImpact();
        // Record the approved terminal result. The current terminal is a
        // simulator, so the "raw response" wraps its SIM id; when a real
        // terminal SDK is integrated, pass its full response map here instead.
        if (!_approvedRecorded) {
          _approvedRecorded = true;
          final checkoutTxn = ref.read(checkoutTransactionControllerProvider);
          checkoutTxn.markApproved(
            method: widget.method,
            amount: next.amount,
            terminalResponse:
                next.terminalResponse ??
                {
                  'transaction_id': next.transactionId,
                  'status': next.status.name,
                },
          );
          // The approval issued the receipt number.
          _reviewReference = checkoutTxn.activeReference;
          // Send the sale to the backend now, in the background (it was
          // queued with the approval above); the shopper goes straight on to
          // the receipt.
          final uuid = checkoutTxn.activeUuid;
          if (uuid != null) {
            ref
                .read(paymentProcessControllerProvider.notifier)
                .registerSale(uuid);
          }
        }
      }
      // A declined / errored attempt is still recorded (for audit) then the
      // active handle is released so a retry starts a fresh record.
      if (prev?.status != next.status &&
          (next.status == PaymentTransactionStatus.declined ||
              next.status == PaymentTransactionStatus.error)) {
        ref
            .read(checkoutTransactionControllerProvider)
            .markFailed(next.message ?? next.status.name);
        // Cancelled on the terminal: the shopper chose to stop, so there's
        // nothing to explain — straight back to the checkout screen.
        if (next.isCancelled) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(paymentProcessControllerProvider.notifier).reset();
            Navigator.of(context).pop(false);
          });
        }
      }
      // The terminal couldn't confirm the outcome: park the record for staff.
      // The shopper is told not to pay again (no retry is offered).
      if (prev?.status != next.status &&
          next.status == PaymentTransactionStatus.needsAttention) {
        HapticFeedback.heavyImpact();
        ref
            .read(checkoutTransactionControllerProvider)
            .markReviewRequired(next.message ?? 'unverified');
      }
      // Once the receipt has been delivered, the sale is done. Before closing,
      // run the post-payment tag-deactivation step (if this kiosk deactivates
      // tags) so the shopper keeps the items in place until every paid tag is
      // marked sold. The dialog only closes after that step is acknowledged.
      if (prev?.status != PaymentTransactionStatus.completed &&
          next.status == PaymentTransactionStatus.completed) {
        HapticFeedback.mediumImpact();
        _onSaleCompleted();
      }
    });

    // When deactivation finishes cleanly, skip the "all set" screen entirely:
    // close the modal and let the normal post-sale flow continue. Partial/failed
    // states still render (they need staff attention), only `done` auto-closes.
    ref.listen<DeactivationState>(deactivationControllerProvider, (prev, next) {
      if (_deactivating &&
          prev?.phase != DeactivationPhase.done &&
          next.phase == DeactivationPhase.done) {
        HapticFeedback.mediumImpact();
        _continueToDetach();
      }
    });

    // The detach step is the last one: once it's done, close the modal.
    ref.listen<DetachState>(detachControllerProvider, (prev, next) {
      if (_detaching &&
          prev?.phase != DetachPhase.done &&
          next.phase == DetachPhase.done) {
        HapticFeedback.mediumImpact();
        _showThankYou();
      }
    });

    // Once thanking, the sale is done: a back press finishes it the same way
    // as the Finish button (the caller then starts over for the next shopper).
    return PopScope(
      canPop: !_thanking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _thanking) _finish();
      },
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(KioskTokens.spaceL),
        // The thank-you is roomier; the card widens to it smoothly.
        child: AnimatedContainer(
          duration: KioskTokens.motionMedium,
          curve: Curves.easeInOutCubic,
          constraints: BoxConstraints(maxWidth: _thanking ? 960 : 640),
          child: _StageContainer(
            child: FadeThroughSwitcher(
              child: _thanking
                  ? ThankYouStage(
                      key: const ValueKey('thank-you'),
                      showTakeItems: _showTakeItems,
                      onFinish: _finish,
                    )
                  : _detaching
                  ? const DetachItemsStage(key: ValueKey('detach'))
                  : _deactivating
                  ? TagDeactivationStage(
                      key: const ValueKey('deactivation'),
                      onDone: _showThankYou,
                    )
                  : _buildStage(context, txn, l10n, fmt),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStage(
    BuildContext context,
    PaymentTransaction txn,
    AppLocalizations l10n,
    NumberFormat fmt,
  ) {
    switch (txn.status) {
      case PaymentTransactionStatus.waitingForCard:
      case PaymentTransactionStatus.processing:
      case PaymentTransactionStatus.idle:
        return _TerminalStage(
          key: const ValueKey('terminal'),
          amount: widget.amount,
          plan: widget.plan,
          fmt: fmt,
          l10n: l10n,
          processing: txn.status == PaymentTransactionStatus.processing,
        );
      case PaymentTransactionStatus.outcomeUnknown:
      case PaymentTransactionStatus.verifyingPayment:
        return _DeliveryStage(
          key: const ValueKey('verifying-payment'),
          title: l10n.paymentVerifyingTitle,
          body: l10n.paymentVerifyingBody,
          kind: _DeliveryKind.verify,
        );
      case PaymentTransactionStatus.needsAttention:
        return _NeedsAttentionStage(
          key: const ValueKey('needs-attention'),
          l10n: l10n,
          reference: _reviewReference,
          onDone: () {
            ref.read(paymentProcessControllerProvider.notifier).reset();
            Navigator.of(context).pop(false);
          },
        );
      case PaymentTransactionStatus.approved:
      case PaymentTransactionStatus.choosingReceipt:
        // The success + receipt-choice steps are merged into one stage: on a
        // successful payment the shopper picks the exchange slip and delivery
        // right here.
        return _SuccessStage(
          key: const ValueKey('success'),
          amount: widget.amount,
          fmt: fmt,
          l10n: l10n,
          onConfirm: (includeExchangeSlip, delivery) =>
              _startDelivery(txn, includeExchangeSlip, delivery),
        );
      case PaymentTransactionStatus.printingReceipt:
        return _DeliveryStage(
          key: const ValueKey('printing'),
          title: l10n.paymentPrintingTitle,
          body: l10n.paymentPrintingBody,
          kind: _DeliveryKind.print,
        );
      case PaymentTransactionStatus.sendingSms:
        return _DeliveryStage(
          key: const ValueKey('sending-sms'),
          title: l10n.paymentSendingSmsTitle,
          body: l10n.paymentSendingSmsBody(
            ref.read(currentShopperProvider).effectivePhone ?? '',
          ),
          kind: _DeliveryKind.sms,
        );
      case PaymentTransactionStatus.declined || PaymentTransactionStatus.error
          when txn.cancelled:
        // Closing (see the listener above): keep the terminal stage up
        // rather than flash the failure stage.
        return _TerminalStage(
          key: const ValueKey('terminal'),
          amount: widget.amount,
          plan: widget.plan,
          fmt: fmt,
          l10n: l10n,
          processing: false,
        );
      case PaymentTransactionStatus.declined:
      case PaymentTransactionStatus.error:
        return _ErrorStage(
          key: const ValueKey('error'),
          l10n: l10n,
          message: txn.message,
          onRetry: () {
            ref.read(paymentProcessControllerProvider.notifier).reset();
            // The failed attempt was recorded and its handle released, so a
            // retry is a new attempt: write-ahead a fresh pending record, or a
            // successful retry would never be recorded (nor posted to the ERP).
            _approvedRecorded = false;
            final reference = _beginAttempt();
            ref
                .read(paymentProcessControllerProvider.notifier)
                .chargeCard(
                  widget.amount,
                  reference: reference,
                  plan: widget.plan,
                );
          },
          onCancel: () {
            ref.read(paymentProcessControllerProvider.notifier).reset();
            Navigator.of(context).pop(false);
          },
        );
      case PaymentTransactionStatus.receiptFailed:
        final choice =
            _receiptChoice ??
            (includeExchangeSlip: false, delivery: ReceiptDelivery.print);
        final other = choice.delivery == ReceiptDelivery.print
            ? ReceiptDelivery.sms
            : ReceiptDelivery.print;
        return _ReceiptFailedStage(
          key: const ValueKey('receipt-failed'),
          l10n: l10n,
          failed: choice.delivery,
          paused: _promptOpen,
          onRetry: () =>
              _startDelivery(txn, choice.includeExchangeSlip, choice.delivery),
          onSwitch: () =>
              _startDelivery(txn, choice.includeExchangeSlip, other),
          onContinue: _continueWithoutReceipt,
        );
      case PaymentTransactionStatus.completed:
        return const SizedBox.shrink(key: ValueKey('completed'));
    }
  }

  /// After a failed delivery: complete the sale without a receipt, then
  /// finalize the transaction recording that none was given.
  void _continueWithoutReceipt() {
    ref.read(paymentProcessControllerProvider.notifier).skipReceipt();
    ref
        .read(checkoutTransactionControllerProvider)
        .finalize(
          delivery: TxnReceiptDelivery.none,
          exchangeSlipPrinted: false,
        );
  }

  /// Called when the sale reaches `completed` (receipt delivered). If this kiosk
  /// deactivates tags and the basket has tag-backed lines, hand off to the
  /// deactivation stage and START the pass; the dialog stays open until the
  /// shopper acknowledges. Otherwise go straight on to the detach step.
  void _onSaleCompleted() {
    final deactivation = ref.read(deactivationControllerProvider.notifier);
    if (deactivation.isApplicable) {
      setState(() => _deactivating = true);
      // Fire-and-forget: the stage watches the controller for progress.
      deactivation.run();
    } else {
      _continueToDetach();
    }
  }

  /// The last post-sale step: if this kiosk has a detacher and the basket has
  /// tagged items, hand off to the detach stage and START the session (it
  /// closes the modal when done). Otherwise close now.
  void _continueToDetach() {
    if (!mounted) return;
    final detach = ref.read(detachControllerProvider.notifier);
    if (!detach.isApplicable) {
      _showThankYou();
      return;
    }
    setState(() {
      _deactivating = false;
      _detaching = true;
    });
    // Fire-and-forget: the stage watches the controller for progress.
    detach.start(reference: _reviewReference ?? 'kiosk-sale');
  }

  /// Every post-sale step is done: thank the shopper, as this dialog's last
  /// stage. Anything still open over it (e.g. the unpaid-tag popup) closes
  /// first.
  void _showThankYou() {
    if (!mounted || _thanking) return;
    final self = ModalRoute.of(context);
    if (self != null) Navigator.of(context).popUntil((route) => route == self);
    setState(() {
      _showTakeItems = !ref
          .read(detachControllerProvider.notifier)
          .itemsTakenToDetacher;
      _deactivating = false;
      _detaching = false;
      _thanking = true;
    });
  }

  /// Close the payment modal after the thank-you, signalling success to the
  /// caller. Once only: the Finish button and its countdown can both fire.
  void _finish() {
    if (!mounted || _finished) return;
    _finished = true;
    Navigator.of(context).pop(true);
  }

  /// Tail of the post-payment handler chain: resolves the delivery target
  /// (prompting for a phone if SMS is chosen and none is on file), assembles the
  /// [ReceiptJob], then hands off to the controller to run the print / SMS
  /// delivery. Reads member + phone from the session-scoped current shopper.
  Future<void> _startDelivery(
    PaymentTransaction txn,
    bool includeExchangeSlip,
    ReceiptDelivery delivery,
  ) async {
    final shopper = ref.read(currentShopperProvider);
    String? phone = shopper.effectivePhone;

    if (delivery == ReceiptDelivery.sms) {
      setState(() => _promptOpen = true);
      try {
        phone = await _confirmSmsPhone(phone);
      } finally {
        if (mounted) setState(() => _promptOpen = false);
      }
      // Backed out — stay on the current step.
      if (phone == null) return;
    }
    _receiptChoice = (
      includeExchangeSlip: includeExchangeSlip,
      delivery: delivery,
    );

    final receipt = _buildReceipt(txn, isExchangeSlip: false);
    final job = ReceiptJob(
      transactionId: txn.transactionId,
      amount: txn.amount,
      receipt: receipt,
      exchangeSlip: includeExchangeSlip
          ? _buildReceipt(txn, isExchangeSlip: true)
          : null,
      phone: delivery == ReceiptDelivery.sms ? phone : null,
      txnUuid: ref.read(checkoutTransactionControllerProvider).activeUuid,
    );

    final delivered = await ref
        .read(paymentProcessControllerProvider.notifier)
        .deliverReceipt(job, delivery: delivery);
    // Failed: the receipt-failed stage takes over (retry / switch / skip).
    if (!delivered) return;

    // Delivery finished — finalize the transaction: mark completed and enqueue
    // the sync outbox rows atomically with the persisted sale.
    ref
        .read(checkoutTransactionControllerProvider)
        .finalize(
          delivery: delivery == ReceiptDelivery.sms
              ? TxnReceiptDelivery.sms
              : TxnReceiptDelivery.print,
          exchangeSlipPrinted: includeExchangeSlip,
          smsPhone: delivery == ReceiptDelivery.sms ? phone : null,
        );
  }

  /// The phone to text the receipt to: confirms the number on file (letting
  /// the shopper change it), or asks for one. Null when the shopper backs out.
  Future<String?> _confirmSmsPhone(String? phone) async {
    if (phone != null) {
      // A number is already on file (member or guest) — confirm it before
      // sending, letting the shopper switch to a different one.
      final confirmed = await showSmsConfirmDialog(context, phone: phone);
      if (confirmed == null || confirmed.isEmpty) return null;
      ref.read(currentShopperProvider.notifier).setPhone(confirmed);
      return confirmed;
    }
    // SMS chosen but no phone captured earlier — ask for it now.
    final entered = await showPhoneEntryDialog(context);
    if (entered == null || entered.isEmpty) return null;
    ref.read(currentShopperProvider.notifier).setPhone(entered);
    return entered;
  }

  /// Assembles a [ReceiptDocument] from the live session cart and the kiosk's
  /// store info. The exchange-slip variant reuses the same lines but is flagged
  /// so the builder omits prices and the totals block.
  ReceiptDocument _buildReceipt(
    PaymentTransaction txn, {
    required bool isExchangeSlip,
  }) {
    final session = ref.read(sessionControllerProvider);
    final kiosk = ref.read(kioskControllerProvider).kiosk;
    final group = ref.read(groupControllerProvider).group;
    final currency = group?.settings.displayCurrency ?? DisplayCurrency.ils;

    // Receipt header: the group name is the title, the location label its
    // subtitle. (Not a printer-config field — it's store data.) Falls back to
    // the kiosk's own name if the group has no name.
    final storeName = group?.name.isNotEmpty == true
        ? group!.name
        : (kiosk?.name ?? '');
    final storeLocation = kiosk?.location?.label ?? '';
    final variantFields = ref.read(variantFieldsProvider);

    final lines = session.items
        .map((cartItem) {
          final item = cartItem.item;
          return ReceiptLine(
            name: item.name,
            variant: item.variantLabel(variantFields),
            barcode: item.barcode,
            // Print the list (pre-discount) price so the lines sum to the printed
            // subtotal; the member discount is shown as its own line and the final
            // total reflects it.
            price: cartItem.lineTotal,
          );
        })
        .toList(growable: false);

    return ReceiptDocument(
      storeName: storeName,
      storeLocation: storeLocation,
      lines: lines,
      subtotal: session.subtotalBeforeMemberDiscount,
      memberDiscount: session.memberDiscountAmount,
      total: txn.amount,
      currency: currency,
      transactionId: txn.transactionId,
      receiptNumber: ref
          .read(checkoutTransactionControllerProvider)
          .activeReceiptNumber,
      timestamp: DateTime.now(),
      isExchangeSlip: isExchangeSlip,
      // The kiosk's receipt language (printer_config.language).
      language:
          ref.read(printerControllerProvider).config?.language ??
          ReceiptLanguage.english,
      // What paid the total, from the terminal's approval (card brand, last
      // four digits, approval code, the payments split). Not on a slip.
      payment: isExchangeSlip
          ? null
          : receiptPaymentFor(
              method: widget.method,
              amount: txn.amount,
              plan: widget.plan,
              approval: txn.terminalResponse,
            ),
    );
  }
}

class _StageContainer extends StatelessWidget {
  const _StageContainer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceXL,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 32,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _TerminalStage extends StatefulWidget {
  const _TerminalStage({
    super.key,
    required this.amount,
    required this.plan,
    required this.fmt,
    required this.l10n,
    required this.processing,
  });

  final double amount;

  /// Shown under the amount when the payment is split.
  final PaymentPlan plan;
  final NumberFormat fmt;
  final AppLocalizations l10n;
  final bool processing;

  @override
  State<_TerminalStage> createState() => _TerminalStageState();
}

class _TerminalStageState extends State<_TerminalStage>
    with TickerProviderStateMixin {
  late final AnimationController _pulse;
  late final AnimationController _tap;
  late final AnimationController _progress;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    // One loop of the card demo: a contactless tap, then a chip insert.
    _tap = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5000),
    )..repeat();
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (widget.processing) _progress.repeat();
  }

  @override
  void didUpdateWidget(covariant _TerminalStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.processing && !oldWidget.processing) {
      _progress.repeat();
    } else if (!widget.processing && oldWidget.processing) {
      _progress.stop();
      _progress.reset();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _tap.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = widget.l10n;
    return SizedBox(
      height: 540,
      child: Column(
        mainAxisSize: MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Flexible (up to 260) so the icon yields height when the text/amount
          // block is tall — e.g. at larger locale font scales — instead of the
          // fixed-height stage overflowing at the bottom.
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: _AnimatedTerminalIcon(
                pulse: _pulse,
                tap: _tap,
                processing: widget.processing,
              ),
            ),
          ),
          const SizedBox(height: KioskTokens.spaceXL),
          Text(
            widget.processing
                ? l10n.paymentTerminalProcessing
                : l10n.paymentTerminalTitle,
            textAlign: TextAlign.center,
            // The same title size as the result stages.
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: KioskTokens.spaceS),
          Text(
            widget.processing
                ? l10n.paymentTerminalProcessingBody
                : l10n.paymentTerminalBody,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: KioskTokens.spaceL),
          if (widget.processing) ...[
            _DashedProgress(
              progress: _progress,
              color: scheme.primary,
              active: true,
            ),
            const SizedBox(height: KioskTokens.spaceL),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(
              KioskTokens.spaceL,
              KioskTokens.spaceM,
              KioskTokens.spaceL,
              KioskTokens.spaceM,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary.withValues(alpha: 0.10),
                  scheme.primary.withValues(alpha: 0.04),
                ],
              ),
              borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.18),
                width: 1.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  l10n.paymentTerminalAmount.toUpperCase(),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceXS),
                // The success stage's amount size: the sum reads the same
                // before and after paying. Shrinks rather than overflows.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.fmt.format(widget.amount),
                    maxLines: 1,
                    style: Theme.of(context).textTheme.displayLarge
                        ?.apply(fontSizeFactor: 1.2)
                        .copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.6,
                          height: 1.0,
                        ),
                  ),
                ),
                if (widget.plan.isSplit) ...[
                  const SizedBox(height: KioskTokens.spaceXS),
                  Text(
                    switch (widget.plan.kind) {
                      PaymentPlanKind.credit => l10n.paymentPlanCreditSummary(
                        widget.plan.payments,
                      ),
                      _ => l10n.paymentPlanInstallmentsSummary(
                        widget.plan.payments,
                      ),
                    },
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedTerminalIcon extends StatelessWidget {
  const _AnimatedTerminalIcon({
    required this.pulse,
    required this.tap,
    required this.processing,
  });

  final AnimationController pulse;

  /// The card demo loop: first half a contactless tap on the screen, second
  /// half a chip insert into the bottom slot.
  final AnimationController tap;
  final bool processing;

  /// Stage the terminal and card are laid out in; scaled down as a whole when
  /// the dialog gives it less room.
  static const Size _stage = Size(260, 300);

  /// Where the terminal's top-left corner sits on the stage.
  static const Offset _terminalAt = Offset(
    (260 - 140) / 2, // centred: (stage width − terminal width) / 2
    12,
  );

  /// The card is drawn at this fraction of its full size (200×124).
  static const double _cardScale = 0.55;
  static const double _cardW = 200 * _cardScale;

  /// How far the card goes into the chip slot when fully inserted.
  static const double _insertDepth = 52;

  static double _ease(double v) =>
      Curves.easeInOutCubic.transform(v.clamp(0.0, 1.0));

  /// 0 → 1 → 0 across [u] with a hold at the peak (fraction [hold]).
  static double _goAndBack(double u, {double hold = 0.3}) {
    final ramp = (1 - hold) / 2;
    if (u < ramp) return _ease(u / ramp);
    if (u > 1 - ramp) return _ease((1 - u) / ramp);
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slotOnStage = _terminalAt.dy + _PaymentTerminalPainter.slotY;
    final tapOnStage = _terminalAt + _PaymentTerminalPainter.tapCenter;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: ClipRect(
        child: SizedBox.fromSize(
          size: _stage,
          child: AnimatedBuilder(
            animation: Listenable.merge([pulse, tap]),
            builder: (context, _) {
              final c = tap.value;
              // Tap phase (first half): the card swings onto the screen.
              final tapping = !processing && c < 0.5;
              final tapIn = tapping ? _goAndBack(c / 0.5) : 0.0;
              // Insert phase (second half, or held while processing): the
              // card rises chip-first into the bottom slot.
              final inserting = processing || c >= 0.5;
              final insertIn = processing
                  ? 1.0
                  : inserting
                  ? _goAndBack((c - 0.5) / 0.5, hold: 0.4)
                  : 0.0;

              // Upright card (rotated a quarter turn, chip end up) whose top
              // edge sits [_insertDepth]·insertIn above the slot.
              final insertTop =
                  slotOnStage - _insertDepth * insertIn + 24 * (1 - insertIn);
              final insertCenter = Offset(
                _stage.width / 2,
                insertTop + _cardW / 2,
              );
              final tapCenter = Offset.lerp(
                tapOnStage + const Offset(96, -70),
                tapOnStage + const Offset(26, 6),
                tapIn,
              )!;

              Widget card(Offset center, double angle, double opacity) =>
                  Positioned(
                    left: center.dx - 100,
                    top: center.dy - 62,
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.rotate(
                        angle: angle,
                        child: Transform.scale(
                          scale: _cardScale,
                          child: _CreditCard(scheme: scheme),
                        ),
                      ),
                    ),
                  );

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // Soft glow behind the device.
                  Positioned(
                    left: 10,
                    top: 20,
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            scheme.primary.withValues(alpha: 0.16),
                            scheme.primary.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Inserted card: behind the device so the part inside the
                  // slot is hidden.
                  if (inserting)
                    card(
                      insertCenter,
                      math.pi / 2,
                      processing ? 1 : (insertIn * 3).clamp(0.0, 1.0),
                    ),
                  Positioned(
                    left: _terminalAt.dx,
                    top: _terminalAt.dy,
                    child: CustomPaint(
                      size: _PaymentTerminalPainter.size,
                      painter: _PaymentTerminalPainter(
                        pulse: pulse.value,
                        processing: processing,
                        accent: scheme.primary,
                      ),
                    ),
                  ),
                  // Tapping card: in front of the screen.
                  if (tapping)
                    card(
                      tapCenter,
                      -0.30 + 0.22 * tapIn,
                      (tapIn * 3).clamp(0.0, 1.0),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A generic countertop PIN-pad card terminal in the classic PAX style (S300 /
/// S80 / D210 family), front view: a graphite body with a glossy black glass
/// panel holding the four EMV contactless status lights and the colour screen,
/// the black physical keypad (1–9, ✱ 0 #, and the red cancel / yellow clear /
/// green enter keys) in its recess, and the chip slot on the bottom edge. No vendor logo — it stands for the device class, not a specific
/// model.
///
/// The lights follow the EMV contactless convention: while waiting the first
/// one blinks; while processing they light in sequence and the screen shows
/// loading dots under the amount.
class _PaymentTerminalPainter extends CustomPainter {
  _PaymentTerminalPainter({
    required this.pulse,
    required this.processing,
    required this.accent,
  });

  static const size = Size(140, 220);

  /// The chip slot's y on the device (the card's insertion line).
  static const slotY = 209.0;

  /// The contactless target on the screen.
  static const tapCenter = Offset(_cx, 66);

  /// 0→1 looping animation value.
  final double pulse;
  final bool processing;

  /// Theme accent, used for the payment app on the screen.
  final Color accent;

  // Two-tone housing: graphite body, glossy black glass panel on top.
  static const _bodyTop = Color(0xFF55585F);
  static const _bodyBottom = Color(0xFF34363B);
  static const _glass = Color(0xFF0C0D0F);
  static const _keyWell = Color(0xFF2A2C30);
  static const _lip = Color(0xFF1E1F23);
  static const _screenBg = Color(0xFFF4F6F8);
  static const _ledOff = Color(0xFF3A3D42);
  static const _ledOn = Color(0xFF2ECC71);
  static const _key = Color(0xFF141518);
  static const _keyTop = Color(0xFF26282C);
  static const _keyText = Color(0xFFE8EAED);
  static const _darkGlyph = Color(0xFF2A2C30);
  static const _red = Color(0xFFE53935);
  static const _yellow = Color(0xFFF9C02D);
  static const _green = Color(0xFF43A047);

  static const _cx = 70.0;
  static const _ledY = 13.0;
  static final _screenRect = RRect.fromLTRBR(
    14,
    24,
    126,
    94,
    const Radius.circular(6),
  );

  // Keypad: 4 rows of 3 digit keys + a row of 3 function keys.
  static const _keysLeft = 16.0;
  static const _keysTop = 104.0;
  static const _keyW = 32.0;
  static const _keyH = 15.0;
  static const _keyGapX = 6.0;
  static const _keyGapY = 4.0;
  static const _digits = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['*', '0', '#'],
  ];

  @override
  void paint(Canvas canvas, Size _) {
    _paintBody(canvas);
    _paintLeds(canvas);
    _paintScreen(canvas);
    _paintKeypad(canvas);
    _paintChipSlot(canvas);
  }

  /// Glossy black panel holding the status lights and the screen.
  static final _glassRect = RRect.fromLTRBR(
    7,
    5,
    133,
    99,
    const Radius.circular(14),
  );

  /// Recess the keypad sits in.
  static final _keyWellRect = RRect.fromLTRBR(
    9,
    100,
    131,
    196,
    const Radius.circular(10),
  );

  void _paintBody(Canvas canvas) {
    final body = RRect.fromLTRBR(
      0,
      0,
      size.width,
      size.height,
      const Radius.circular(20),
    );
    canvas.drawRRect(
      body.shift(const Offset(0, 8)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_bodyTop, _bodyBottom],
        ).createShader(body.outerRect),
    );
    canvas.drawRRect(
      body.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.10),
    );
    // Darker front lip along the bottom, around the chip slot.
    canvas.save();
    canvas.clipRRect(body);
    canvas.drawRect(
      Rect.fromLTRB(0, 198, size.width, size.height),
      Paint()..color = _lip,
    );
    canvas.restore();
    // Glossy glass panel with a diagonal sheen.
    canvas.drawRRect(_glassRect, Paint()..color = _glass);
    canvas.save();
    canvas.clipRRect(_glassRect);
    canvas.drawPath(
      Path()
        ..moveTo(_glassRect.left, _glassRect.top)
        ..lineTo(_glassRect.left + 70, _glassRect.top)
        ..lineTo(_glassRect.left + 30, _glassRect.bottom)
        ..lineTo(_glassRect.left, _glassRect.bottom)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.04),
    );
    canvas.restore();
    // Keypad recess.
    canvas.drawRRect(_keyWellRect, Paint()..color = _keyWell);
    canvas.drawRRect(
      _keyWellRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: 0.35),
    );
  }

  void _paintLeds(Canvas canvas) {
    const count = 4;
    const gap = 12.0;
    final lit = processing
        ? (pulse * (count + 1)).floor().clamp(0, count)
        : (pulse < 0.5 ? 1 : 0);
    for (var i = 0; i < count; i++) {
      final center = Offset(_cx + (i - (count - 1) / 2) * gap, _ledY);
      final on = i < lit;
      if (on) {
        canvas.drawCircle(
          center,
          5.5,
          Paint()
            ..color = _ledOn.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
      canvas.drawCircle(center, 2.8, Paint()..color = on ? _ledOn : _ledOff);
    }
  }

  void _paintScreen(Canvas canvas) {
    final r = _screenRect;
    canvas.drawRRect(r, Paint()..color = _screenBg);
    canvas.save();
    canvas.clipRRect(r);
    final faint = Colors.black.withValues(alpha: 0.18);

    // Amount (accent), then a caption line — or loading dots while processing.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(_cx, r.top + 11), width: 60, height: 8),
        const Radius.circular(4),
      ),
      Paint()..color = accent,
    );
    if (processing) {
      for (var i = 0; i < 3; i++) {
        final on = (pulse * 3).floor() % 3 == i;
        canvas.drawCircle(
          Offset(_cx + (i - 1) * 10, r.top + 22),
          on ? 3 : 2.2,
          Paint()..color = on ? accent : faint,
        );
      }
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(_cx, r.top + 22),
            width: 40,
            height: 3.5,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = faint,
      );
    }

    // Contactless target, with pulse rings while waiting.
    if (!processing) {
      for (var i = 0; i < 2; i++) {
        final p = (pulse + i / 2) % 1;
        canvas.drawCircle(
          tapCenter,
          15 + p * 16,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = accent.withValues(alpha: (1 - p) * 0.30),
        );
      }
    }
    canvas.drawCircle(
      tapCenter,
      15,
      Paint()..color = accent.withValues(alpha: 0.08),
    );
    _paintContactlessMark(canvas, tapCenter.translate(-6, 0), 10, accent, 2);
    canvas.restore();
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.black.withValues(alpha: 0.6),
    );
  }

  void _paintKeypad(Canvas canvas) {
    Rect keyRect(int row, int col) => Rect.fromLTWH(
      _keysLeft + col * (_keyW + _keyGapX),
      _keysTop + row * (_keyH + _keyGapY),
      _keyW,
      _keyH,
    );
    final keyShadow = Paint()..color = Colors.black.withValues(alpha: 0.6);

    // A key cap: drop shadow, a vertical gradient from a lit top edge to
    // [color], and a faint highlight along the top.
    void key(Rect rect, Color color) {
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(4));
      canvas.drawRRect(rr.shift(const Offset(0, 1.8)), keyShadow);
      final top = color == _key
          ? _keyTop
          : Color.lerp(color, Colors.white, 0.18)!;
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, color],
          ).createShader(rect),
      );
      canvas.drawLine(
        Offset(rect.left + 4, rect.top + 0.8),
        Offset(rect.right - 4, rect.top + 0.8),
        Paint()
          ..strokeWidth = 0.8
          ..color = Colors.white.withValues(alpha: 0.18),
      );
    }

    for (var row = 0; row < _digits.length; row++) {
      for (var col = 0; col < 3; col++) {
        final rect = keyRect(row, col);
        key(rect, _key);
        final label = TextPainter(
          text: TextSpan(
            text: _digits[row][col],
            style: const TextStyle(
              color: _keyText,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        label.paint(
          canvas,
          rect.center - Offset(label.width / 2, label.height / 2),
        );
        label.dispose();
      }
    }

    // Function row: cancel (red ✕), clear (yellow ‹), enter (green ✓).
    final glyph = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    final cancel = keyRect(4, 0);
    key(cancel, _red);
    final c = cancel.center;
    canvas
      ..drawLine(c.translate(-3.5, -3.5), c.translate(3.5, 3.5), glyph)
      ..drawLine(c.translate(3.5, -3.5), c.translate(-3.5, 3.5), glyph);
    final clear = keyRect(4, 1);
    key(clear, _yellow);
    final k = clear.center;
    canvas.drawPath(
      Path()
        ..moveTo(k.dx + 2, k.dy - 4)
        ..lineTo(k.dx - 2.5, k.dy)
        ..lineTo(k.dx + 2, k.dy + 4),
      glyph..color = _darkGlyph,
    );
    final enter = keyRect(4, 2);
    key(enter, _green);
    final e = enter.center;
    canvas.drawPath(
      Path()
        ..moveTo(e.dx - 4, e.dy)
        ..lineTo(e.dx - 1, e.dy + 3)
        ..lineTo(e.dx + 4.5, e.dy - 3.5),
      glyph..color = Colors.white,
    );
  }

  void _paintChipSlot(Canvas canvas) {
    final slot = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(_cx, slotY), width: 84, height: 6),
      const Radius.circular(3),
    );
    canvas.drawRRect(slot, Paint()..color = Colors.black);
    canvas.drawRRect(
      slot.inflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.14),
    );
  }

  /// The contactless symbol: four concentric arcs opening to the right,
  /// starting at [origin], the largest of radius [radius].
  static void _paintContactlessMark(
    Canvas canvas,
    Offset origin,
    double radius,
    Color color,
    double stroke,
  ) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (var i = 1; i <= 4; i++) {
      final r = radius * i / 4;
      canvas.drawArc(
        Rect.fromCircle(center: origin.translate(r * 0.15, 0), radius: r),
        -math.pi / 4,
        math.pi / 2,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PaymentTerminalPainter old) =>
      old.pulse != pulse ||
      old.processing != processing ||
      old.accent != accent;
}

class _CreditCard extends StatelessWidget {
  const _CreditCard({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 200,
      height: 124,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, Colors.black, 0.35) ?? scheme.primary,
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        // A light edge keeps a dark (e.g. black-accent) card distinct from
        // the dark terminal it's tapped on / inserted into.
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.45),
            blurRadius: 28,
            spreadRadius: -4,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Chip.
              Container(
                width: 32,
                height: 24,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFD86B), Color(0xFFB68A2C)],
                  ),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      color: Colors.black.withValues(alpha: 0.2),
                    ),
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      color: Colors.black.withValues(alpha: 0.2),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.wifi_rounded,
                size: 22,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ],
          ),
          const Spacer(),
          // Faux card number.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 4; i++)
                Container(
                  width: 30,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'KIOSK PAY',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedProgress extends StatelessWidget {
  const _DashedProgress({
    required this.progress,
    required this.color,
    required this.active,
  });

  final Animation<double> progress;
  final Color color;
  final bool active;

  static const int segments = 4;

  @override
  Widget build(BuildContext context) {
    final mutedColor = color.withValues(alpha: 0.18);
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final activeIndex = active
            ? (progress.value * segments).floor().clamp(0, segments - 1)
            : -1;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(segments, (i) {
            final isOn = i == activeIndex;
            return Padding(
              padding: EdgeInsets.only(
                left: i == 0 ? 0 : 4,
                right: i == segments - 1 ? 0 : 4,
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: 42,
                height: 6,
                decoration: BoxDecoration(
                  color: isOn ? color : mutedColor,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: isOn
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.45),
                            blurRadius: 8,
                            spreadRadius: -1,
                          ),
                        ]
                      : null,
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class _SuccessStage extends StatefulWidget {
  const _SuccessStage({
    super.key,
    required this.amount,
    required this.fmt,
    required this.l10n,
    required this.onConfirm,
  });

  final double amount;
  final NumberFormat fmt;
  final AppLocalizations l10n;

  /// Called when the shopper picks a delivery, with whether to include an
  /// exchange slip. This is the merged success + receipt-choice action.
  final void Function(bool includeExchangeSlip, ReceiptDelivery delivery)
  onConfirm;

  @override
  State<_SuccessStage> createState() => _SuccessStageState();
}

class _SuccessStageState extends State<_SuccessStage>
    with TickerProviderStateMixin {
  late final AnimationController _entry;
  bool _includeExchangeSlip = false;

  @override
  void initState() {
    super.initState();
    _entry = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..forward();
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  static const Color _success = Color(0xFF1F9D55);
  static const Color _onSuccess = Colors.white;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = widget.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: KioskTokens.spaceS),
        SizedBox(
          height: 150,
          child: AnimatedBuilder(
            animation: _entry,
            builder: (context, _) {
              final ring = Curves.easeOutCubic.transform(
                (_entry.value * 1.4).clamp(0.0, 1.0),
              );
              final check = Curves.easeOutCubic.transform(
                ((_entry.value - 0.35) / 0.65).clamp(0.0, 1.0),
              );
              return Stack(
                alignment: Alignment.center,
                children: [
                  Transform.scale(
                    scale: 0.8 + 0.2 * ring,
                    child: Container(
                      width: 160,
                      height: 160,
                      decoration: BoxDecoration(
                        color: _success.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: ring,
                    child: Container(
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        color: _success,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: _success.withValues(alpha: 0.45),
                            blurRadius: 32,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                    ),
                  ),
                  CustomPaint(
                    size: const Size(80, 80),
                    painter: _CheckmarkPainter(
                      progress: check,
                      color: _onSuccess,
                    ),
                  ),
                  // sparkles
                  for (var i = 0; i < 8; i++)
                    _Sparkle(
                      angle: (i / 8) * 2 * math.pi,
                      progress: ring,
                      color: _success,
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Text(
          l10n.paymentSuccessTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineLarge?.copyWith(
            color: _success,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Text(
          widget.fmt.format(widget.amount),
          // A step above the largest theme size, still following the screen's
          // title scale.
          style: Theme.of(context).textTheme.displayLarge
              ?.apply(fontSizeFactor: 1.2)
              .copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
        ),
        // Receipt options, merged in from the former "Your receipt" step.
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          l10n.receiptSectionTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: scheme.onSurface,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        _ExchangeSlipCheckbox(
          label: l10n.exchangeSlipYes,
          value: _includeExchangeSlip,
          onChanged: (v) => setState(() => _includeExchangeSlip = v),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Row(
          children: [
            Expanded(
              child: _DeliveryButton(
                icon: Icons.print_rounded,
                label: l10n.receiptDeliveryPrint,
                onTap: () => widget.onConfirm(
                  _includeExchangeSlip,
                  ReceiptDelivery.print,
                ),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: _DeliveryButton(
                icon: Icons.sms_rounded,
                label: l10n.receiptDeliverySms,
                onTap: () =>
                    widget.onConfirm(_includeExchangeSlip, ReceiptDelivery.sms),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Sparkle extends StatelessWidget {
  const _Sparkle({
    required this.angle,
    required this.progress,
    required this.color,
  });

  final double angle;
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final distance = 70 + 30 * progress;
    final dx = math.cos(angle) * distance;
    final dy = math.sin(angle) * distance;
    final opacity = (1 - progress).clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset(dx, dy),
      child: Opacity(
        opacity: opacity,
        child: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  _CheckmarkPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final p1 = Offset(size.width * 0.22, size.height * 0.54);
    final p2 = Offset(size.width * 0.44, size.height * 0.74);
    final p3 = Offset(size.width * 0.80, size.height * 0.34);

    final firstLen = (p2 - p1).distance;
    final secondLen = (p3 - p2).distance;
    final total = firstLen + secondLen;
    final drawn = progress * total;

    final path = Path()..moveTo(p1.dx, p1.dy);
    if (drawn <= firstLen) {
      final t = drawn / firstLen;
      path.lineTo(p1.dx + (p2.dx - p1.dx) * t, p1.dy + (p2.dy - p1.dy) * t);
    } else {
      path.lineTo(p2.dx, p2.dy);
      final t = ((drawn - firstLen) / secondLen).clamp(0.0, 1.0);
      path.lineTo(p2.dx + (p3.dx - p2.dx) * t, p2.dy + (p3.dy - p2.dy) * t);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CheckmarkPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// A single, tappable checkbox row for opting into the exchange slip.
class _ExchangeSlipCheckbox extends StatelessWidget {
  const _ExchangeSlipCheckbox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(KioskTokens.radiusLarge);
    // Checked: a light card outlined in the accent colour, so the choice
    // reads clearly and stays legible (a filled accent-tinted row made the
    // label hard to read). Unchecked: the plain grey row.
    return AnimatedContainer(
      duration: KioskTokens.motionFast,
      curve: Curves.easeOut,
      height: KioskTokens.touchTargetLarge + KioskTokens.spaceS,
      decoration: BoxDecoration(
        color: value ? scheme.surface : scheme.surfaceContainerHigh,
        borderRadius: radius,
        border: Border.all(
          color: value ? scheme.primary : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // Tapping anywhere on the row toggles the checkbox.
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceL),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  // Checkbox has no size property; scale it up.
                  child: Transform.scale(
                    scale: 1.5,
                    child: Checkbox(
                      value: value,
                      onChanged: (v) => onChanged(v ?? false),
                      activeColor: scheme.primary,
                      checkColor: scheme.onPrimary,
                      side: BorderSide(color: scheme.outline, width: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          KioskTokens.radiusSmall,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: KioskTokens.spaceM),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: value ? scheme.onSurface : scheme.onSurfaceVariant,
                      fontSize: 24,
                      fontWeight: value ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DeliveryButton extends StatelessWidget {
  const _DeliveryButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 32),
      // Shrink-to-fit on a single line so a long label (e.g. "שלחו לי SMS")
      // scales down on narrow screens instead of wrapping to two lines.
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label.toUpperCase(),
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      ),
      style: FilledButton.styleFrom(foregroundColor: Colors.white),
    );
  }
}

enum _DeliveryKind { print, sms, verify }

/// In-flight delivery animation: a printer emitting a receipt (print) or an
/// envelope flying to a phone (SMS). Pure animation — it auto-completes when the
/// controller's delivery future resolves.
class _DeliveryStage extends StatefulWidget {
  const _DeliveryStage({
    super.key,
    required this.title,
    required this.body,
    required this.kind,
  });

  final String title;
  final String body;
  final _DeliveryKind kind;

  @override
  State<_DeliveryStage> createState() => _DeliveryStageState();
}

class _DeliveryStageState extends State<_DeliveryStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop;

  @override
  void initState() {
    super.initState();
    _loop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: KioskTokens.spaceS),
        SizedBox(
          height: 210,
          child: widget.kind == _DeliveryKind.print
              ? const _ReceiptPrinterAnimation()
              : AnimatedBuilder(
                  animation: _loop,
                  builder: (context, _) {
                    final t = Curves.easeInOut.transform(_loop.value);
                    return widget.kind == _DeliveryKind.sms
                        ? _SmsAnimation(t: t, scheme: scheme)
                        : _LookupAnimation(t: t, scheme: scheme);
                  },
                ),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Text(
          widget.body,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        _DashedProgress(progress: _loop, color: scheme.primary, active: true),
        const SizedBox(height: KioskTokens.spaceS),
      ],
    );
  }
}

/// A gently pulsing magnifier — the kiosk asking the terminal about a charge.
class _LookupAnimation extends StatelessWidget {
  const _LookupAnimation({required this.t, required this.scheme});

  final double t;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final pulse = 0.92 + 0.08 * math.sin(t * math.pi);
    return Center(
      child: Transform.scale(
        scale: pulse,
        child: Container(
          width: 150,
          height: 150,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.manage_search_rounded,
            size: 80,
            color: scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

/// A counter-top thermal receipt printer printing in a loop, drawn in the
/// detacher animation's style: the receipt feeds up out of the paper slot
/// already printed (header, items, total, barcode) while the status LED
/// blinks green and the housing hums; a check pops once it is out, then the
/// slip is torn off and the loop restarts. Shown at rest (receipt out) when the
/// system asks for reduced motion.
class _ReceiptPrinterAnimation extends StatefulWidget {
  const _ReceiptPrinterAnimation();

  @override
  State<_ReceiptPrinterAnimation> createState() =>
      _ReceiptPrinterAnimationState();
}

class _ReceiptPrinterAnimationState extends State<_ReceiptPrinterAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop
        ..stop()
        ..value = 0.75;
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SizedBox.fromSize(
        size: _ReceiptPrinterPainter.size,
        child: CustomPaint(
          painter: _ReceiptPrinterPainter(
            progress: _loop,
            counter: scheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _ReceiptPrinterPainter extends CustomPainter {
  _ReceiptPrinterPainter({required this.progress, required this.counter})
    : super(repaint: progress);

  static const size = Size(240, 210);

  final Animation<double> progress;

  /// Counter-top line colour.
  final Color counter;

  static const _cx = 120.0;
  static const _baseY = 198.0;

  /// The paper slot on the printer's top face: the receipt rises from here.
  static const _slotY = 112.0;
  static const _paperW = 84.0;
  static const _paperLength = 100.0;

  static const _green = Color(0xFF1F9D55);
  static const _ledIdle = Color(0xFF5B6268);
  static const _ink = Color(0xFFA7AFB6);
  static const _inkDark = Color(0xFF4A5157);

  /// 0→1 across [begin, end] of the loop, eased.
  static double _seg(double t, double begin, double end) => Curves
      .easeInOutCubic
      .transform(((t - begin) / (end - begin)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size _) {
    final t = progress.value;
    // Timeline: print (feed) .04–.66, check .66–.78, tear off .84–1.
    final feed = ((t - 0.04) / 0.62).clamp(0.0, 1.0);
    final printing = feed > 0 && feed < 1;
    final check = ((t - 0.66) / 0.12).clamp(0.0, 1.0);
    final tear = _seg(t, 0.84, 1);
    final blink = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 8);
    final led = printing
        ? Color.lerp(_ledIdle, _green, 0.35 + 0.65 * blink)!
        : feed >= 1 && tear < 1
        ? _green
        : _ledIdle;
    // The mechanism's hum while it feeds.
    final hum = printing ? math.sin(t * 2 * math.pi * 60) * 0.6 : 0.0;

    _paintCounter(canvas);
    canvas.save();
    canvas.translate(hum, 0);
    _paintHousing(canvas, led);
    if (feed > 0 && tear < 1) {
      // Torn off, the slip lifts away and fades.
      final top = _slotY - _paperLength * feed - 22 * tear;
      canvas.saveLayer(
        Rect.fromLTWH(0, 0, size.width, _slotY + 1),
        Paint()..color = Colors.black.withValues(alpha: 1 - tear),
      );
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width, _slotY + 1));
      _paintReceipt(canvas, top);
      canvas.restore();
    }
    _paintSlotLip(canvas);
    canvas.restore();
    if (check > 0 && tear < 1) {
      _paintCheck(
        canvas,
        Offset(_cx + _paperW / 2 + 6, _slotY - _paperLength + 10 - 22 * tear),
        Curves.elasticOut.transform(check),
        1 - tear,
      );
    }
  }

  void _paintCounter(Canvas canvas) {
    canvas.drawLine(
      const Offset(8, _baseY + 1),
      const Offset(232, _baseY + 1),
      Paint()
        ..color = counter
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The printer: a dark front body, its lighter top face with the paper
  /// slot, a feed button and the status LED on the front.
  void _paintHousing(Canvas canvas, Color led) {
    // Soft shadow on the counter.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(_cx, _baseY),
        width: 180,
        height: 10,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    // Top face (seen slightly from above).
    final top = RRect.fromLTRBR(46, 98, 194, 126, const Radius.circular(12));
    canvas.drawRRect(
      top,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6B737A), Color(0xFF4A5157)],
        ).createShader(top.outerRect),
    );
    // Front body.
    final body = RRect.fromLTRBAndCorners(
      46,
      118,
      194,
      _baseY,
      topLeft: const Radius.circular(6),
      topRight: const Radius.circular(6),
      bottomLeft: const Radius.circular(16),
      bottomRight: const Radius.circular(16),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3A4045), Color(0xFF23272A)],
        ).createShader(body.outerRect),
    );
    // Highlight along the body's top edge and a groove across the front.
    canvas.drawLine(
      const Offset(54, 119),
      const Offset(186, 119),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 1.5,
    );
    canvas.drawLine(
      const Offset(60, 136),
      const Offset(180, 136),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..strokeWidth = 1.5,
    );
    // The paper slot (the receipt is drawn over it, the lip over the receipt).
    canvas.drawRRect(
      RRect.fromLTRBR(
        70,
        _slotY - 3,
        170,
        _slotY + 3,
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF15181A),
    );
    // Feed button.
    final button = RRect.fromLTRBR(62, 156, 90, 164, const Radius.circular(4));
    canvas.drawRRect(button, Paint()..color = const Color(0xFF4A5157));
    canvas.drawRRect(
      button,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF7D868D),
    );
    // Status LED, with a glow.
    final ledRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(172, 160), width: 14, height: 6),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      ledRect.inflate(3),
      Paint()
        ..color = led.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(ledRect, Paint()..color = led);
  }

  /// The slot's front lip, over the bottom of the paper so the receipt looks
  /// to come out of the printer.
  void _paintSlotLip(Canvas canvas) {
    canvas.drawRRect(
      RRect.fromLTRBR(66, _slotY, 174, _slotY + 4, const Radius.circular(2)),
      Paint()..color = const Color(0xFF5A6268),
    );
  }

  /// The printed slip, full length, its top edge at [top] (only the part above
  /// the slot shows).
  void _paintReceipt(Canvas canvas, double top) {
    const left = _cx - _paperW / 2;
    const right = _cx + _paperW / 2;
    final bottom = top + _paperLength;
    // Torn (zigzag) top edge, from the previous slip.
    const teeth = 7;
    const tooth = _paperW / teeth;
    final paper = Path()..moveTo(left, bottom);
    paper.lineTo(left, top + 3);
    for (var i = 0; i < teeth; i++) {
      paper
        ..lineTo(left + tooth * (i + 0.5), top)
        ..lineTo(left + tooth * (i + 1), top + 3);
    }
    paper
      ..lineTo(right, bottom)
      ..close();
    canvas.drawShadow(paper, Colors.black, 3, false);
    canvas.drawPath(
      paper,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.white, Color(0xFFEDEFF2)],
        ).createShader(Rect.fromLTRB(left, top, right, bottom)),
    );

    final ink = Paint()..color = _ink;
    final dark = Paint()..color = _inkDark;
    void bar(double x, double y, double w, double h, Paint paint) =>
        canvas.drawRRect(
          RRect.fromLTRBR(
            x,
            top + y,
            x + w,
            top + y + h,
            Radius.circular(h / 2),
          ),
          paint,
        );
    // Header: store name and a sub-line.
    bar(_cx - 20, 12, 40, 5, dark);
    bar(_cx - 26, 22, 52, 3, ink);
    // Items: name … price.
    for (final y in const [33.0, 41.0, 49.0]) {
      bar(left + 10, y, 34, 3, ink);
      bar(right - 24, y, 14, 3, ink);
    }
    // Dashed rule, then the total.
    for (var x = left + 10; x < right - 10; x += 7) {
      bar(x, 58, 4, 1.5, ink);
    }
    bar(left + 10, 65, 24, 4, dark);
    bar(right - 30, 65, 20, 4, dark);
    // Barcode.
    const widths = [2.0, 1.0, 3.0, 1.0, 1.0, 2.0, 1.0, 3.0, 2.0, 1.0, 2.0, 1.0];
    var x = _cx - 25;
    for (var i = 0; x < _cx + 25; i++) {
      final w = widths[i % widths.length];
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, top + 78, w, 13), dark);
      x += w + 1.5;
    }
  }

  /// A green check badge that pops in ([scale]) once the receipt is out.
  void _paintCheck(Canvas canvas, Offset center, double scale, double opacity) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    canvas.drawCircle(
      Offset.zero,
      15,
      Paint()
        ..color = _green.withValues(alpha: 0.35 * opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      Offset.zero,
      13,
      Paint()..color = _green.withValues(alpha: opacity),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-5.5, 0.5)
        ..lineTo(-1.5, 4.5)
        ..lineTo(6, -4),
      Paint()
        ..color = Colors.white.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReceiptPrinterPainter oldDelegate) =>
      oldDelegate.counter != counter || oldDelegate.progress != progress;
}

/// An envelope rising toward a phone, with SMS bubbles — the SMS-sending loop.
class _SmsAnimation extends StatelessWidget {
  const _SmsAnimation({required this.t, required this.scheme});

  final double t;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Phone outline.
        Container(
          width: 96,
          height: 168,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
            border: Border.all(color: scheme.outlineVariant, width: 3),
          ),
        ),
        // Envelope floating up and fading as it "sends".
        Transform.translate(
          offset: Offset(0, 30 - 70 * t),
          child: Opacity(
            opacity: (1 - t).clamp(0.0, 1.0),
            child: Container(
              width: 64,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.4),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Icon(
                Icons.mail_rounded,
                color: scheme.onPrimary,
                size: 28,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The charge didn't go through (declined, cancelled, timed out): an animated
/// cross in the success stage's style, the reason in large type, and the way
/// out — try again or leave checkout.
class _ErrorStage extends StatefulWidget {
  const _ErrorStage({
    super.key,
    required this.l10n,
    required this.message,
    required this.onRetry,
    required this.onCancel,
  });

  final AppLocalizations l10n;
  final String? message;
  final VoidCallback onRetry;
  final VoidCallback onCancel;

  @override
  State<_ErrorStage> createState() => _ErrorStageState();
}

class _ErrorStageState extends State<_ErrorStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Shown at rest when the system asks for reduced motion.
    if (MediaQuery.disableAnimationsOf(context)) {
      _entry.value = 1;
    } else if (!_entry.isAnimating && _entry.value == 0) {
      _entry.forward();
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = widget.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 150,
          child: AnimatedBuilder(
            animation: _entry,
            builder: (context, _) => _ErrorBadge(progress: _entry.value),
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Text(
          l10n.paymentDeclinedTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineLarge?.copyWith(
            color: _ErrorBadge.failure,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: KioskTokens.spaceM,
            vertical: KioskTokens.spaceM,
          ),
          decoration: BoxDecoration(
            color: scheme.errorContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
          ),
          child: Text(
            widget.message ?? l10n.paymentDeclinedBody,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              color: scheme.onSurface,
              fontSize: 26,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: widget.onCancel,
                icon: const Icon(Icons.close_rounded),
                label: ButtonLabel(l10n.cancel),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: FilledButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: ButtonLabel(l10n.paymentRetry),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The failure mark at [progress] (0 → 1) of its entrance — the success
/// stage's badge in red: the halo and disc pop in, the cross draws in the
/// checkmark's stroke, then the badge gives a short damped "no" shake.
class _ErrorBadge extends StatelessWidget {
  const _ErrorBadge({required this.progress});

  final double progress;

  /// Fixed like the success green, so the white mark reads in either theme.
  static const Color failure = Color(0xFFD32F2F);
  static const Color _onFailure = Colors.white;

  @override
  Widget build(BuildContext context) {
    final ring = Curves.easeOutCubic.transform(
      (progress * 1.4).clamp(0.0, 1.0),
    );
    final cross = Curves.easeOutCubic.transform(
      ((progress - 0.35) / 0.45).clamp(0.0, 1.0),
    );
    final shakeT = ((progress - 0.8) / 0.2).clamp(0.0, 1.0);
    final shake = math.sin(shakeT * math.pi * 4) * 8 * (1 - shakeT);
    return Transform.translate(
      offset: Offset(shake, 0),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.scale(
            scale: 0.8 + 0.2 * ring,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                color: failure.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Transform.scale(
            scale: ring,
            child: Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                color: failure,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: failure.withValues(alpha: 0.45),
                    blurRadius: 32,
                    spreadRadius: 4,
                  ),
                ],
              ),
            ),
          ),
          CustomPaint(
            size: const Size(80, 80),
            painter: _CrossPainter(progress: cross, color: _onFailure),
          ),
        ],
      ),
    );
  }
}

/// A cross drawn stroke by stroke as [progress] goes 0 → 1, in the same pen
/// as [_CheckmarkPainter].
class _CrossPainter extends CustomPainter {
  _CrossPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    void stroke(Offset from, Offset to, double t) {
      if (t <= 0) return;
      canvas.drawLine(from, Offset.lerp(from, to, t.clamp(0.0, 1.0))!, paint);
    }

    const lo = 0.28;
    const hi = 0.72;
    final w = size.width;
    final h = size.height;
    stroke(Offset(w * lo, h * lo), Offset(w * hi, h * hi), progress * 2);
    stroke(Offset(w * hi, h * lo), Offset(w * lo, h * hi), progress * 2 - 1);
  }

  @override
  bool shouldRepaint(_CrossPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// The receipt couldn't be printed / sent. The payment went through, so the
/// shopper is never stuck here: they can try again, get the receipt the other
/// way, or continue without it — which also happens on its own after
/// [autoContinueAfter], so an abandoned kiosk recovers. The countdown is held
/// while a phone prompt is open over the dialog ([paused]).
class _ReceiptFailedStage extends StatefulWidget {
  const _ReceiptFailedStage({
    super.key,
    required this.l10n,
    required this.failed,
    required this.paused,
    required this.onRetry,
    required this.onSwitch,
    required this.onContinue,
  });

  static const autoContinueAfter = Duration(seconds: 45);

  final AppLocalizations l10n;

  /// The delivery that failed.
  final ReceiptDelivery failed;

  final bool paused;
  final VoidCallback onRetry;

  /// Use the other delivery (SMS ↔ print).
  final VoidCallback onSwitch;
  final VoidCallback onContinue;

  @override
  State<_ReceiptFailedStage> createState() => _ReceiptFailedStageState();
}

class _ReceiptFailedStageState extends State<_ReceiptFailedStage> {
  Timer? _timer;
  late int _secondsLeft;

  @override
  void initState() {
    super.initState();
    _restartCountdown();
  }

  @override
  void didUpdateWidget(_ReceiptFailedStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused != widget.paused) _restartCountdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Start the countdown from the top (held while [paused]).
  void _restartCountdown() {
    _timer?.cancel();
    _secondsLeft = _ReceiptFailedStage.autoContinueAfter.inSeconds;
    if (widget.paused) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsLeft <= 1) {
        timer.cancel();
        widget.onContinue();
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  /// Stop the countdown, then run [action] (the stage leaves on success).
  void _act(VoidCallback action) {
    _timer?.cancel();
    HapticFeedback.selectionClick();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final printFailed = widget.failed == ReceiptDelivery.print;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PopBadge(
          icon: printFailed
              ? Icons.print_disabled_rounded
              : Icons.sms_failed_rounded,
          color: _PopBadge.warning,
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Text(
          printFailed
              ? l10n.receiptPrintFailedTitle
              : l10n.receiptSmsFailedTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        _Callout(color: _PopBadge.warning, text: l10n.receiptFailedBody),
        const SizedBox(height: KioskTokens.spaceL),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _act(widget.onRetry),
                icon: const Icon(Icons.refresh_rounded),
                label: _OneLine(l10n.receiptRetry),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _act(widget.onSwitch),
                icon: Icon(
                  printFailed ? Icons.sms_rounded : Icons.print_rounded,
                ),
                label: _OneLine(
                  printFailed
                      ? l10n.receiptSendSmsInstead
                      : l10n.receiptPrintInstead,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: KioskTokens.spaceS),
        // Continue without a receipt — which also happens on its own: the
        // countdown is part of the label (held while a phone prompt is open).
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: () => _act(widget.onContinue),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, KioskTokens.touchTargetLarge),
              foregroundColor: scheme.onSurfaceVariant,
              textStyle: theme.textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.arrow_forward_rounded, size: 28),
            label: ButtonLabel(
              widget.paused
                  ? l10n.receiptContinueWithout
                  : '${l10n.receiptContinueWithout}  ·  $_secondsLeft',
            ),
          ),
        ),
      ],
    );
  }
}

/// A button label kept on one line: a long translation shrinks to fit.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}

/// The message under a result title, in large type on a soft tint of the
/// stage's [color].
class _Callout extends StatelessWidget {
  const _Callout({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(KioskTokens.spaceM),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleLarge?.copyWith(
          color: theme.colorScheme.onSurface,
          fontSize: 24,
          fontWeight: FontWeight.w500,
          height: 1.4,
        ),
      ),
    );
  }
}

/// The result badge of the success / failure stages around an [icon]: a soft
/// halo and a glowing disc pop in, then the icon. Shown at rest when the
/// system asks for reduced motion.
class _PopBadge extends StatefulWidget {
  const _PopBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  /// Something to know, but the payment went through (e.g. no receipt).
  static const Color warning = Color(0xFFE08A00);

  @override
  State<_PopBadge> createState() => _PopBadgeState();
}

class _PopBadgeState extends State<_PopBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entry.value = 1;
    } else if (!_entry.isAnimating && _entry.value == 0) {
      _entry.forward();
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    return SizedBox(
      height: 150,
      child: AnimatedBuilder(
        animation: _entry,
        builder: (context, _) {
          final ring = Curves.easeOutCubic.transform(
            (_entry.value * 1.4).clamp(0.0, 1.0),
          );
          final icon = Curves.easeOutBack.transform(
            ((_entry.value - 0.35) / 0.65).clamp(0.0, 1.0),
          );
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 0.8 + 0.2 * ring,
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Transform.scale(
                scale: ring,
                child: Container(
                  width: 132,
                  height: 132,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.45),
                        blurRadius: 32,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                ),
              ),
              Opacity(
                opacity: icon.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: icon,
                  child: Icon(widget.icon, size: 68, color: Colors.white),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The payment outcome couldn't be confirmed with the terminal. The shopper is
/// told NOT to pay again (no retry button — a blind retry could charge twice)
/// and given the receipt reference for staff, who resolve it from the admin
/// transaction screen ("Check with terminal").
class _NeedsAttentionStage extends StatelessWidget {
  const _NeedsAttentionStage({
    super.key,
    required this.l10n,
    required this.reference,
    required this.onDone,
  });

  final AppLocalizations l10n;
  final String? reference;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _PopBadge(
          icon: Icons.support_agent_rounded,
          color: _ErrorBadge.failure,
        ),
        const SizedBox(height: KioskTokens.spaceM),
        Text(
          l10n.paymentNeedsAttentionTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineLarge?.copyWith(
            color: _ErrorBadge.failure,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceM),
        _Callout(
          color: _ErrorBadge.failure,
          text: l10n.paymentNeedsAttentionBody,
        ),
        if (reference != null) ...[
          const SizedBox(height: KioskTokens.spaceM),
          SelectableText(
            l10n.paymentNeedsAttentionReference(reference!),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
        const SizedBox(height: KioskTokens.spaceL),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onDone,
            child: ButtonLabel(l10n.paymentNeedsAttentionDismiss),
          ),
        ),
      ],
    );
  }
}
