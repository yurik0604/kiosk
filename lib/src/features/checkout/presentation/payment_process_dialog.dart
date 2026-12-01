import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/phone_entry_dialog.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../catalog/domain/catalog_item_display.dart';
import '../../detacher/data/detach_controller.dart';
import '../../detacher/presentation/detach_items_stage.dart';
import '../../group/data/group_controller.dart';
import '../../group/domain/display_currency.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../member/data/current_shopper_controller.dart';
import '../../printer/domain/receipt_document.dart';
import '../../session/data/session_controller.dart';
import '../../transaction/data/checkout_transaction_controller.dart';
import '../../transaction/domain/transaction_enums.dart';
import '../data/deactivation_controller.dart';
import '../data/payment_process_controller.dart';
import '../data/receipt_delivery_service.dart';
import '../domain/payment_method.dart';
import '../domain/payment_transaction.dart';
import 'tag_deactivation_stage.dart';

/// Shared height for the post-payment success and receipt-choice stages so the
/// modal doesn't visually jump between them. Sized to fit the taller
/// (receipt-choice) content, with the shorter success content centered within.
const double _resultStageHeight = 660;

Future<bool> showPaymentProcessDialog({
  required BuildContext context,
  required double amount,
  required PaymentMethod method,
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'payment-process',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (ctx, _, _) =>
        _PaymentProcessDialog(amount: amount, method: method),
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
  const _PaymentProcessDialog({required this.amount, required this.method});

  final double amount;
  final PaymentMethod method;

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
        _beginAttempt();
        ref
            .read(paymentProcessControllerProvider.notifier)
            .chargeCard(widget.amount);
      }
    });
  }

  /// Kiosk receipt number of the current attempt — the detach session's
  /// reference.
  String? _saleReference;

  /// Write-ahead a pending record for a new charge attempt.
  void _beginAttempt() {
    final checkoutTxn = ref.read(checkoutTransactionControllerProvider);
    checkoutTxn.begin();
    _saleReference = checkoutTxn.activeReceiptNumber;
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
          // Kiosks with an ERP record the sale there before the receipt step
          // (the outbox row was enqueued atomically with the approval above).
          // Deferred a microtask: this listener runs while the payment
          // provider is notifying, and registerSale updates that same state.
          final uuid = checkoutTxn.activeUuid;
          final payment = ref.read(paymentProcessControllerProvider.notifier);
          if (uuid != null) {
            Future.microtask(() => payment.registerSale(uuid));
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
        _closeDialog();
      }
    });

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(KioskTokens.spaceL),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: _StageContainer(
          child: AnimatedSwitcher(
            duration: KioskTokens.motionMedium,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
                  child: child,
                ),
              );
            },
            layoutBuilder: (currentChild, previousChildren) {
              return Stack(
                alignment: Alignment.center,
                children: [...previousChildren, ?currentChild],
              );
            },
            child: _detaching
                ? const DetachItemsStage(key: ValueKey('detach'))
                : _deactivating
                ? TagDeactivationStage(
                    key: const ValueKey('deactivation'),
                    onDone: _closeDialog,
                  )
                : _buildStage(context, txn, l10n, fmt),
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
          fmt: fmt,
          l10n: l10n,
          processing: txn.status == PaymentTransactionStatus.processing,
        );
      case PaymentTransactionStatus.registeringSale:
        return _DeliveryStage(
          key: const ValueKey('registering-sale'),
          title: l10n.paymentRegisteringSaleTitle,
          body: l10n.paymentRegisteringSaleBody,
          kind: _DeliveryKind.register,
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
            _beginAttempt();
            ref
                .read(paymentProcessControllerProvider.notifier)
                .chargeCard(widget.amount);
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
          message: txn.message,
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
      _closeDialog();
      return;
    }
    setState(() {
      _deactivating = false;
      _detaching = true;
    });
    // Fire-and-forget: the stage watches the controller for progress.
    detach.start(reference: _saleReference ?? 'kiosk-sale');
  }

  /// Close the payment modal, signalling success to the caller. Anything
  /// still open over it (e.g. the unpaid-tag popup) closes first, so the pop
  /// always lands on this modal.
  void _closeDialog() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final self = ModalRoute.of(context);
    if (self != null) navigator.popUntil((route) => route == self);
    navigator.pop(true);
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

    final lines = session.items
        .map((cartItem) {
          final item = cartItem.item;
          final variantParts = <String>[
            if (item.size.isNotEmpty) item.size,
            if (item.color.isNotEmpty) item.color,
          ];
          return ReceiptLine(
            name: item.name,
            variant: variantParts.join(' · '),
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
      invoiceNumber: txn.invoiceNumber,
      receiptNumber: ref
          .read(checkoutTransactionControllerProvider)
          .activeReceiptNumber,
      timestamp: DateTime.now(),
      isExchangeSlip: isExchangeSlip,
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
    required this.fmt,
    required this.l10n,
    required this.processing,
  });

  final double amount;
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
    _tap = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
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
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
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
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.fmt.format(widget.amount),
                  style: Theme.of(context).textTheme.displayMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.6,
                    height: 1.0,
                  ),
                ),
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
  final AnimationController tap;
  final bool processing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: Listenable.merge([pulse, tap]),
      builder: (context, _) {
        final p = pulse.value;
        final t = Curves.easeInOut.transform(tap.value);
        final cardLift = processing ? 0.0 : (-18 * t);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            // Outer soft glow.
            Container(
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
            // NFC ripple waves above the card.
            for (var i = 0; i < 3; i++)
              Positioned(
                top: 8 + ((p + i / 3) % 1) * -40,
                child: Opacity(
                  opacity: (1 - ((p + i / 3) % 1)).clamp(0.0, 1.0) * 0.55,
                  child: _NfcArc(
                    color: scheme.primary,
                    width: 70 + ((p + i / 3) % 1) * 60,
                  ),
                ),
              ),
            // Payment terminal (bottom slab).
            Positioned(
              bottom: 6,
              child: _TerminalDevice(scheme: scheme, processing: processing),
            ),
            // Floating credit card.
            Transform.translate(
              offset: Offset(0, -56 + cardLift),
              child: Transform.rotate(
                angle: processing ? 0 : -0.06 + 0.02 * t,
                child: _CreditCard(scheme: scheme),
              ),
            ),
          ],
        );
      },
    );
  }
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

class _TerminalDevice extends StatelessWidget {
  const _TerminalDevice({required this.scheme, required this.processing});

  final ColorScheme scheme;
  final bool processing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 140,
      height: 48,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(14),
          bottom: Radius.circular(6),
        ),
        border: Border.all(color: scheme.outlineVariant, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 88,
            height: 6,
            decoration: BoxDecoration(
              color: processing
                  ? scheme.primary
                  : scheme.primary.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              5,
              (i) => Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: scheme.outline.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
              ),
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

class _NfcArc extends StatelessWidget {
  const _NfcArc({required this.color, required this.width});

  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(width, width * 0.55),
      painter: _NfcArcPainter(color: color),
    );
  }
}

class _NfcArcPainter extends CustomPainter {
  _NfcArcPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromLTWH(0, 0, size.width, size.height * 2);
    canvas.drawArc(rect, math.pi * 1.15, math.pi * 0.7, false, paint);
  }

  @override
  bool shouldRepaint(_NfcArcPainter oldDelegate) => oldDelegate.color != color;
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
    return SizedBox(
      height: _resultStageHeight,
      child: Column(
        mainAxisSize: MainAxisSize.max,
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
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: _success,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: KioskTokens.spaceS),
          Text(
            widget.fmt.format(widget.amount),
            style: Theme.of(context).textTheme.displayMedium?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: KioskTokens.spaceM),
          // Framing text: confirm approval and prompt for a receipt choice.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceS),
            child: Text(
              l10n.paymentSuccessReceiptPrompt,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
          // Receipt options, merged in from the former "Your receipt" step.
          const Spacer(),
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
                  onTap: () => widget.onConfirm(
                    _includeExchangeSlip,
                    ReceiptDelivery.sms,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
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
    return SizedBox(
      height: KioskTokens.touchTargetLarge + KioskTokens.spaceS,
      child: Material(
        color: value ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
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
                      color: scheme.onSurface,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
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
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      ),
      style: FilledButton.styleFrom(foregroundColor: Colors.white),
    );
  }
}

enum _DeliveryKind { print, sms, register }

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
    return SizedBox(
      height: 540,
      child: Column(
        mainAxisSize: MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 200,
            child: AnimatedBuilder(
              animation: _loop,
              builder: (context, _) {
                final t = Curves.easeInOut.transform(_loop.value);
                return switch (widget.kind) {
                  _DeliveryKind.print => _PrinterAnimation(
                    t: t,
                    scheme: scheme,
                  ),
                  _DeliveryKind.sms => _SmsAnimation(t: t, scheme: scheme),
                  _DeliveryKind.register => _RegisterSaleAnimation(
                    t: t,
                    scheme: scheme,
                  ),
                };
              },
            ),
          ),
          const SizedBox(height: KioskTokens.spaceL),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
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
        ],
      ),
    );
  }
}

/// A gently pulsing invoice document — the sale being recorded in the ERP.
class _RegisterSaleAnimation extends StatelessWidget {
  const _RegisterSaleAnimation({required this.t, required this.scheme});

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
            Icons.receipt_long_rounded,
            size: 80,
            color: scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

/// The printer-emitting-a-receipt loop (extracted from the former receipt
/// stage).
class _PrinterAnimation extends StatelessWidget {
  const _PrinterAnimation({required this.t, required this.scheme});

  final double t;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          top: 60,
          child: Container(
            width: 180,
            height: 80,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
              border: Border.all(color: scheme.outlineVariant, width: 2),
            ),
            child: Center(
              child: Container(
                width: 140,
                height: 6,
                decoration: BoxDecoration(
                  color: scheme.outline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 60 - (40 * t),
          child: Container(
            width: 130,
            height: 70 + (60 * t),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < 5; i++) ...[
                    Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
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

class _ErrorStage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.close_rounded, size: 72, color: scheme.error),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          l10n.paymentDeclinedTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            color: scheme.error,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Text(
          message ?? l10n.paymentDeclinedBody,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onCancel,
                child: Text(l10n.cancel),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: FilledButton(
                onPressed: onRetry,
                child: Text(l10n.paymentRetry),
              ),
            ),
          ],
        ),
      ],
    );
  }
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
    required this.message,
    required this.paused,
    required this.onRetry,
    required this.onSwitch,
    required this.onContinue,
  });

  static const autoContinueAfter = Duration(seconds: 45);

  final AppLocalizations l10n;

  /// The delivery that failed.
  final ReceiptDelivery failed;

  /// Why it failed (shown small, for staff).
  final String? message;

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
    final message = widget.message;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            printFailed
                ? Icons.print_disabled_rounded
                : Icons.sms_failed_rounded,
            size: 68,
            color: scheme.onErrorContainer,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceL),
        Text(
          printFailed
              ? l10n.receiptPrintFailedTitle
              : l10n.receiptSmsFailedTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Text(
          l10n.receiptFailedBody,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        if (message != null && message.isNotEmpty) ...[
          const SizedBox(height: KioskTokens.spaceXS),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
            ),
          ),
        ],
        const SizedBox(height: KioskTokens.spaceL),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _act(widget.onRetry),
                child: Text(l10n.receiptRetry),
              ),
            ),
            const SizedBox(width: KioskTokens.spaceS),
            Expanded(
              child: FilledButton(
                onPressed: () => _act(widget.onSwitch),
                child: Text(
                  printFailed
                      ? l10n.receiptSendSmsInstead
                      : l10n.receiptPrintInstead,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: KioskTokens.spaceS),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: () => _act(widget.onContinue),
            child: Text(l10n.receiptContinueWithout),
          ),
        ),
        if (!widget.paused)
          Text(
            l10n.receiptAutoContinue(_secondsLeft),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
