import 'dart:async';

import '../../../../core/logging/app_logger.dart';
import '../../../kiosk/domain/kiosk_payment_config.dart';
import '../../domain/payment_plan.dart';
import '../../domain/payment_terminal.dart';
import '../../domain/payment_transaction.dart';
import 'synqpay_approval.dart';
import 'synqpay_client.dart';
import 'synqpay_http_transport.dart';
import 'synqpay_settings.dart';
import 'synqpay_transport.dart';

final _log = AppLogger.instance;

/// The kiosk's one link to a Synqpay terminal. The terminal takes a single
/// client connection at a time, and the native driver is a singleton, so every
/// adapter and the payment-terminal settings screen share it.
final SynqpayClient synqpaySharedClient = SynqpayClient(
  RoutingSynqpayTransport(),
);

/// [PaymentTerminal] over Synqpay (docs.synqpay.com) on a PAX / Castles /
/// Ingenico terminal on the store network, over the transport the terminal
/// serves: HTTP(S) (8443 / 8000) or TCP through the official Synqpay Driver
/// (9443 / 9000).
///
/// - charge → `startTransaction` SALE (amount in agorot, `referenceId` = the
///   kiosk's transaction uuid, unique for the device's lifetime), with
///   `transactionEvent` notifications for the card / PIN / authorization steps
///   and the shopper's [PaymentPlan] as its `creditTerms` (see [creditTerms]);
/// - lookup → `getTransaction` by `REF_ID` (the device must be idle);
/// - void → `startTransaction` VOID on the original reference (before
///   settlement only);
/// - cancel → `cancel` (accepted while waiting for the card).
///
/// Money safety: `declined` / `error` only when the terminal says no money
/// moved or the request never reached it; anything else (connection lost, no
/// answer, an unexpected result) is `outcomeUnknown`, which the kiosk resolves
/// through [lookup].
class SynqpayPaymentTerminal implements PaymentTerminal {
  SynqpayPaymentTerminal({
    required this.settings,
    SynqpayClient? client,
    this.chargeTimeout = const Duration(minutes: 5),
    this.idleWait = const Duration(seconds: 10),
    this.pollInterval = const Duration(milliseconds: 500),
  }) : _client = client ?? synqpaySharedClient;

  /// The registry's builder: refuses (as missing settings) a terminal that
  /// hasn't been paired, so card payment stays off until it is.
  factory SynqpayPaymentTerminal.fromConfig(KioskPaymentConfig config) {
    final settings = SynqpaySettings.fromConfig(config);
    final missing = [
      if (settings.host.isEmpty) 'host',
      if (!settings.isPaired) 'api_key',
    ];
    if (missing.isNotEmpty) throw PaymentSettingsMissing(missing);
    return SynqpayPaymentTerminal(settings: settings);
  }

  final SynqpaySettings settings;
  final SynqpayClient _client;

  /// Longest a sale may take end to end (card wait, PIN, authorization) before
  /// its outcome counts as unknown.
  final Duration chargeTimeout;

  /// How long [lookup] / [voidCharge] wait for the device to become idle.
  final Duration idleWait;
  final Duration pollInterval;

  /// How long a void may take (it goes online to the host).
  static const Duration voidTimeout = Duration(seconds: 60);

  /// How long [cancel] keeps retrying while the device isn't cancelable yet.
  static const Duration cancelWindow = Duration(seconds: 5);

  /// From `getTerminalStatus`, for the approval's `terminal_name`.
  String? _terminalName;

  _Charge? _active;

  @override
  TerminalCapabilities get capabilities => const TerminalCapabilities(
    canLookup: true,
    canVoid: true,
    canSplitPayments: true,
  );

  @override
  Future<void> initialize() async {
    if (settings.ignoredPort case final port?) {
      _log.w(
        'Synqpay: port $port is configured, but the driver uses '
        '${settings.endpoint.port} for ${settings.tls ? 'TLS' : 'TCP'}',
      );
    }
    try {
      await _client.connect(settings.endpoint);
      final status = await terminalStatus();
      _log.i(
        'Synqpay: terminal ${status['terminalId'] ?? '?'} '
        '"${status['terminalName'] ?? ''}" is ${status['status'] ?? status['terminalStatus'] ?? '?'}',
      );
      await _client.call(
        'setConfig',
        params: {
          'config': {
            'printTransactionReceipt': settings.printOnTerminal
                ? 'CARDHOLDER_ONLY'
                : 'NONE',
          },
        },
      );
    } on Exception catch (e) {
      _log.w(
        'Synqpay: terminal not ready at ${settings.endpoint.describe}: $e',
      );
    }
  }

  /// `getTerminalStatus`: terminalId, terminalName, status (READY,
  /// SETTLE_NEEDED, …), lastSettlement.
  Future<Map<String, dynamic>> terminalStatus() async {
    await _client.connect(settings.endpoint);
    final status = await _client.call('getTerminalStatus') ?? const {};
    final name = status['terminalName'];
    if (name is String && name.isNotEmpty) _terminalName = name;
    return status;
  }

  /// `getDeviceInfo`: brand, model, serialNumber, appVersion, localIP, ….
  Future<Map<String, dynamic>> deviceInfo() async {
    await _client.connect(settings.endpoint);
    return await _client.call('getDeviceInfo') ?? const {};
  }

  /// Runs a settlement with Shva now (the device also settles on its own at
  /// its configured time). Returns `{result, settlement}`.
  Future<Map<String, dynamic>> settle() async {
    await _client.connect(settings.endpoint);
    await _waitUntilIdle();
    return await _client.call(
          'settlement',
          params: {'host': 'SHVA'},
          timeout: const Duration(minutes: 3),
        ) ??
        const {};
  }

  @override
  Future<void> dispose() async {
    await cancel();
    await _client.close();
  }

  /// `getStatus`, outside the call queue so a charge in progress doesn't hold
  /// it up (the same call the idle wait polls mid-transaction).
  @override
  Future<TerminalHealth> checkHealth() async {
    try {
      await _client.connect(settings.endpoint);
      final status = await _client.call(
        'getStatus',
        exclusive: false,
        timeout: healthTimeout,
      );
      return status == null ? TerminalHealth.offline : TerminalHealth.online;
    } on Exception catch (e) {
      _log.d('Synqpay: health check failed: $e');
      return TerminalHealth.offline;
    }
  }

  /// How long [checkHealth] waits for the terminal to answer.
  static const Duration healthTimeout = Duration(seconds: 5);

  // --------------------------------------------------------------------------
  // Charge
  // --------------------------------------------------------------------------

  @override
  Stream<PaymentTransaction> charge(
    double amount, {
    required String reference,
    PaymentPlan plan = PaymentPlan.single,
  }) {
    final controller = StreamController<PaymentTransaction>();
    final charge = _Charge(reference, amount, plan, controller);
    _active = charge;
    charge.emit(PaymentTransactionStatus.waitingForCard);
    unawaited(_run(charge));
    return controller.stream;
  }

  Future<void> _run(_Charge c) async {
    final events = _client.notifications
        .where((n) => n.method == 'transactionEvent')
        .listen((n) => c.progress(n.params['type'] as String?));
    try {
      c.finish(await _sale(c));
    } finally {
      await events.cancel();
      if (identical(_active, c)) _active = null;
    }
  }

  /// Runs the sale and turns its outcome into the final status.
  Future<PaymentTransaction> _sale(_Charge c) async {
    try {
      await _client.connect(settings.endpoint);
    } on SynqpayNotSentException catch (e) {
      return c.result(PaymentTransactionStatus.error, message: e.message);
    }
    if (c.cancelRequested) {
      return c.result(
        PaymentTransactionStatus.error,
        message: 'cancelled',
        cancelled: true,
      );
    }
    c.sent = true;
    try {
      final result = await _client.call(
        'startTransaction',
        params: {
          'paymentMethod': 'CREDIT_CARD',
          'transactionType': 'SALE',
          'referenceId': c.reference,
          'amount': toMinorUnits(c.amount),
          'currency': settings.currency,
          'notifyEvents': true,
          ...creditTerms(c.plan),
        },
        timeout: chargeTimeout,
      );
      return _saleOutcome(c, result);
    } on SynqpayRpcException catch (e) {
      // The terminal refused the request: nothing was processed — except a
      // reference it already knows, whose outcome must be looked up.
      if (e.code == SynqpayErrorCode.transactionAlreadyExist) {
        return c.result(
          PaymentTransactionStatus.outcomeUnknown,
          message: 'the terminal already has this transaction',
        );
      }
      return c.result(PaymentTransactionStatus.error, message: _refusal(e));
    } on SynqpayNotSentException catch (e) {
      return c.result(PaymentTransactionStatus.error, message: e.message);
    } on SynqpayNoResponseException catch (e) {
      return c.result(
        PaymentTransactionStatus.outcomeUnknown,
        message: e.message,
      );
    } on Exception catch (e) {
      return c.result(PaymentTransactionStatus.outcomeUnknown, message: '$e');
    }
  }

  PaymentTransaction _saleOutcome(_Charge c, Map<String, dynamic>? result) {
    if (result == null) {
      return c.result(
        PaymentTransactionStatus.outcomeUnknown,
        message: 'empty answer to startTransaction',
      );
    }
    final outcome = result['result'] as String?;
    final transaction = result['transaction'];
    final txn = transaction is Map<String, dynamic> ? transaction : null;
    final status = txn?['transactionStatus'] as String?;
    final transactionId = txn?['transactionId'] as String?;

    if (status == null || !synqpayChargedStatuses.contains(status)) {
      // Why the sale didn't go through, as the terminal reported it (no card
      // data: the entry mode says how the card was read, if it was).
      _log.i(
        'Synqpay: sale ${c.reference} ended unpaid: result=$outcome, '
        'status=$status, entry=${txn?['panEntryMode']}, '
        'host=${txn?['hostErrorCode']} ${txn?['hostErrorMessage'] ?? ''}',
      );
    }
    if (result['commandStatus'] != 'COMPLETED') {
      // Only with flow control, which the kiosk never asks for.
      return c.result(
        PaymentTransactionStatus.outcomeUnknown,
        message: 'transaction not completed (${result['commandStatus']})',
        transactionId: transactionId,
      );
    }
    if (status != null && synqpayChargedStatuses.contains(status)) {
      // Money moved — even if a cancel was asked for in the meantime.
      return c.result(
        PaymentTransactionStatus.approved,
        transactionId: transactionId,
        terminalResponse: synqpayApproval(txn!, terminalName: _terminalName),
      );
    }
    if (status != null && synqpayNotChargedStatuses.contains(status)) {
      return c.result(
        outcome == 'HOST_ERROR'
            ? PaymentTransactionStatus.declined
            : PaymentTransactionStatus.error,
        transactionId: transactionId,
        message: _declineMessage(outcome, txn),
        cancelled: outcome == 'CANCELED',
      );
    }
    if (status == null && _beforeAuthorization.contains(outcome)) {
      // Ended before the card reached the host: nothing was charged.
      return c.result(
        PaymentTransactionStatus.error,
        transactionId: transactionId,
        message: _declineMessage(outcome, txn),
        cancelled: outcome == 'CANCELED',
      );
    }
    return c.result(
      PaymentTransactionStatus.outcomeUnknown,
      transactionId: transactionId,
      message: 'unexpected result $outcome / ${status ?? 'no status'}',
    );
  }

  /// `result` values that end a sale before authorization (no transaction
  /// status needed to know nothing was charged).
  static const _beforeAuthorization = {
    'CANCELED',
    'TIMEOUT',
    'SMART_READER_ERROR',
    'SMART_CARD_ERROR',
    'NONE_CREDIT_CARD',
    'CARD_NOT_ALLOWED',
  };

  static String _declineMessage(String? outcome, Map<String, dynamic>? txn) {
    final host = txn?['hostErrorMessage'];
    if (host is String && host.trim().isNotEmpty) return host.trim();
    return switch (outcome) {
      'CANCELED' => 'cancelled',
      'TIMEOUT' => 'no card was presented in time',
      'SMART_READER_ERROR' ||
      'SMART_CARD_ERROR' => 'the card could not be read',
      'NONE_CREDIT_CARD' || 'CARD_NOT_ALLOWED' => 'this card is not accepted',
      'NETWORK_ERROR' => 'the terminal has no connection to the card company',
      _ => 'declined (${outcome ?? 'no result'})',
    };
  }

  static String _refusal(SynqpayRpcException e) => switch (e.code) {
    SynqpayErrorCode.illegalState ||
    SynqpayErrorCode.screenNotReady => 'the terminal is busy — try again',
    SynqpayErrorCode.hostNotReady =>
      'the terminal needs a settlement before it can take payments',
    SynqpayErrorCode.paymentMethodDisabled =>
      'card payment is off on the terminal',
    SynqpayErrorCode.insufficientBattery => 'the terminal battery is too low',
    SynqpayErrorCode.illegalRequest =>
      'the terminal refused the sale (${e.data ?? e.message})',
    _ => 'the terminal refused the sale: ${e.message}',
  };

  /// The `startTransaction` credit-terms fields for [plan]: none for a single
  /// payment (the terminal's default, `REGULAR`); `INSTALLMENTS` with the
  /// payments after the first (the terminal divides the amount equally and
  /// adds the remainder to the first payment); `CREDIT` with the total number
  /// of payments (the card company divides, with its interest).
  static Map<String, Object> creditTerms(PaymentPlan plan) =>
      switch (plan.kind) {
        PaymentPlanKind.single => const {},
        PaymentPlanKind.installments => {
          'creditTerms': 'INSTALLMENTS',
          'noOtherInstallmentPayments': plan.payments - 1,
        },
        PaymentPlanKind.credit => {
          'creditTerms': 'CREDIT',
          'noCreditPayments': plan.payments,
        },
      };

  /// Major units (shekels) → the minor units Synqpay expects (agorot).
  static int toMinorUnits(double amount) => (amount * 100).round();

  // --------------------------------------------------------------------------
  // Cancel
  // --------------------------------------------------------------------------

  /// Cancels the charge in progress, if any, and waits for it to end. The
  /// terminal only accepts it while waiting for the card or for input; once
  /// authorization has started the charge runs to its real outcome (which is
  /// still reported — an approval is never hidden).
  @override
  Future<void> cancel() async {
    final c = _active;
    if (c == null || c.isDone) return;
    c.cancelRequested = true;
    if (c.sent) await _requestCancel(c);
    await c.done.timeout(
      chargeTimeout,
      onTimeout: () => _log.w('Synqpay: charge ${c.reference} still running'),
    );
  }

  Future<void> _requestCancel(_Charge c) async {
    final deadline = DateTime.now().add(cancelWindow);
    while (!c.isDone) {
      try {
        await _client.call(
          'cancel',
          params: {'referenceId': c.reference},
          exclusive: false,
          timeout: const Duration(seconds: 5),
        );
        return;
      } on SynqpayRpcException catch (e) {
        // Not cancelable (yet): the request may not have started, or the card
        // is already being authorized.
        if (e.code != SynqpayErrorCode.illegalState ||
            DateTime.now().isAfter(deadline)) {
          _log.w('Synqpay: cancel of ${c.reference} refused: $e');
          return;
        }
      } on Exception catch (e) {
        _log.w('Synqpay: cancel of ${c.reference} failed: $e');
        return;
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  // --------------------------------------------------------------------------
  // Recovery: lookup and void
  // --------------------------------------------------------------------------

  @override
  Future<TerminalLookupResult> lookup(String reference) async {
    final Map<String, dynamic>? found;
    try {
      await _client.connect(settings.endpoint);
      await _waitUntilIdle();
      found = await _client.call(
        'getTransaction',
        params: {'lookupMethod': 'REF_ID', 'lookupValue': reference},
      );
    } on SynqpayRpcException catch (e) {
      if (e.code == SynqpayErrorCode.transactionNotFound) {
        return const TerminalLookupResult(TerminalLookupStatus.notFound);
      }
      return TerminalLookupResult.unavailable('$e');
    } on Exception catch (e) {
      return TerminalLookupResult.unavailable('$e');
    }

    final transaction = found?['transaction'];
    final status = transaction is Map<String, dynamic>
        ? transaction['transactionStatus'] as String?
        : null;
    if (status != null && synqpayChargedStatuses.contains(status)) {
      return TerminalLookupResult(
        TerminalLookupStatus.approved,
        terminalResponse: synqpayApproval(
          transaction as Map<String, dynamic>,
          terminalName: _terminalName,
        ),
      );
    }
    if (status != null && synqpayNotChargedStatuses.contains(status)) {
      return TerminalLookupResult(
        TerminalLookupStatus.declined,
        message: status,
      );
    }
    return TerminalLookupResult.unavailable(
      'unexpected transaction status ${status ?? '(none)'}',
    );
  }

  @override
  Future<bool> voidCharge(String reference) async {
    await _client.connect(settings.endpoint);
    await _waitUntilIdle();
    try {
      final result = await _client.call(
        'startTransaction',
        params: {
          'paymentMethod': 'CREDIT_CARD',
          'transactionType': 'VOID',
          'referenceId': reference,
        },
        timeout: voidTimeout,
      );
      final transaction = result?['transaction'];
      final status = transaction is Map
          ? transaction['transactionStatus']
          : null;
      _log.i('Synqpay: void of $reference → ${result?['result']} / $status');
      return status == 'VOIDED';
    } on SynqpayRpcException catch (e) {
      if (e.code == SynqpayErrorCode.illegalTransactionStatus) {
        // Already voided (an earlier attempt whose answer was lost), or
        // settled and no longer voidable: the journal says which.
        final now = await lookup(reference);
        return now.status == TerminalLookupStatus.declined &&
            now.message == 'VOIDED';
      }
      _log.w('Synqpay: void of $reference refused: $e');
      return false;
    }
  }

  /// Waits (up to [idleWait]) for the device to finish what it is doing —
  /// `getTransaction` and a VOID need it idle.
  Future<void> _waitUntilIdle() async {
    final deadline = DateTime.now().add(idleWait);
    while (true) {
      try {
        final status = await _client.call('getStatus', exclusive: false);
        if (_idleStates.contains(status?['deviceStatus'])) return;
      } on SynqpayRpcException {
        return; // let the real call report it
      }
      if (DateTime.now().isAfter(deadline)) return;
      await Future<void>.delayed(pollInterval);
    }
  }

  static const _idleStates = {'IDLE', 'SCREEN_OFF', 'SCREEN_BUSY'};
}

/// One charge in progress.
class _Charge {
  _Charge(this.reference, this.amount, this.plan, this._controller);

  final String reference;
  final double amount;
  final PaymentPlan plan;
  final StreamController<PaymentTransaction> _controller;
  final Completer<void> _done = Completer<void>();

  /// `startTransaction` went out (a cancel must go to the terminal).
  bool sent = false;
  bool cancelRequested = false;
  PaymentTransactionStatus _last = PaymentTransactionStatus.idle;

  Future<void> get done => _done.future;
  bool get isDone => _done.isCompleted;

  PaymentTransaction result(
    PaymentTransactionStatus status, {
    String? message,
    String? transactionId,
    Map<String, dynamic>? terminalResponse,
    bool cancelled = false,
  }) => PaymentTransaction(
    status: status,
    transactionId: transactionId,
    amount: amount,
    message: message,
    terminalResponse: terminalResponse,
    cancelled: cancelled,
  );

  void emit(PaymentTransactionStatus status) {
    if (isDone || status == _last) return;
    _last = status;
    _controller.add(result(status));
  }

  /// A `transactionEvent` from the terminal.
  void progress(String? type) => switch (type) {
    'WAITING_FOR_CARD' => emit(PaymentTransactionStatus.waitingForCard),
    'CARD_DETECTED' ||
    'PIN_STARTED' ||
    'ENTER_CVV' ||
    'ENTER_CARDHOLDER_ID' ||
    'COMBINED_CARD' ||
    'CREDIT_CONFORMATION' ||
    'AUTHORIZATION_STARTED' => emit(PaymentTransactionStatus.processing),
    _ => null,
  };

  void finish(PaymentTransaction outcome) {
    if (isDone) return;
    _log.i(
      'Synqpay: charge $reference ($plan) → ${outcome.status.name}'
      '${outcome.message == null ? '' : ' (${outcome.message})'}',
    );
    _controller.add(outcome);
    unawaited(_controller.close());
    _done.complete();
  }
}
