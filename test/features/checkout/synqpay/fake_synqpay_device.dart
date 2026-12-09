import 'dart:async';
import 'dart:convert';

import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_transport.dart';

/// What the fake terminal does with the next sale.
enum FakeSaleOutcome {
  approve,

  /// The card company declines (`HOST_ERROR` / `DECLINED`).
  decline,

  /// No card presented in time (`TIMEOUT`, no transaction status).
  timeout,

  /// Charged, then the connection drops before the answer is delivered.
  chargeThenDropConnection,

  /// The terminal answers `GENERAL_ERROR` with no transaction status.
  generalError,
}

/// An in-memory Synqpay terminal speaking the documented JSON-RPC
/// (docs.synqpay.com/api): sale / void / getTransaction over a journal keyed by
/// `referenceId` (unique for the device's lifetime), `cancel` while waiting for
/// the card, `transactionEvent` notifications, pairing.
class FakeSynqpayDevice implements SynqpayTransport {
  FakeSynqpayDevice({this.cardDelay = Duration.zero});

  /// How long the terminal waits for the card (a cancel lands in here).
  Duration cardDelay;
  FakeSaleOutcome nextSale = FakeSaleOutcome.approve;
  bool reachable = true;
  String serialNumber = '1850123456';
  String otp = '123456';
  String issuedKey = '1234abcd';

  /// The terminal's journal: every transaction it ever started.
  final Map<String, Map<String, dynamic>> journal = {};
  final List<String> methods = [];
  SynqpayEndpoint? endpoint;

  bool _connected = false;
  String _deviceStatus = 'IDLE';
  Completer<void>? _cardWait;
  String? _waitingRef;
  bool _cancelled = false;
  int _uid = 0;

  final _events = StreamController<SynqpayLinkEvent>.broadcast();

  @override
  Stream<SynqpayLinkEvent> get events => _events.stream;

  @override
  Future<void> configure(SynqpayEndpoint endpoint) async {
    this.endpoint = endpoint;
    _connected = reachable;
    _events.add(
      SynqpayConnectionEvent(
        reachable
            ? SynqpayLinkStatus.connected
            : SynqpayLinkStatus.connectError,
      ),
    );
  }

  @override
  Future<bool> isConnected() async => _connected;

  void dropConnection() {
    _connected = false;
    _events.add(const SynqpayConnectionEvent(SynqpayLinkStatus.disconnected));
  }

  @override
  Future<void> close() async => _connected = false;

  @override
  Future<String> send(String json) async {
    if (!_connected) throw const SynqpayNotSentException('not connected');
    final request = jsonDecode(json) as Map<String, dynamic>;
    final id = request['id'];
    final method = request['method'] as String;
    final params = (request['params'] as Map<String, dynamic>?) ?? const {};
    methods.add(method);
    try {
      final result = await _handle(method, params);
      return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result});
    } on _RpcError catch (e) {
      return jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': e.code, 'message': e.message},
      });
    }
  }

  Future<Object?> _handle(String method, Map<String, dynamic> params) async {
    switch (method) {
      case 'getStatus':
        return {'cancelable': _cardWait != null, 'deviceStatus': _deviceStatus};
      case 'getTerminalStatus':
        return {
          'terminalId': '0881198',
          'terminalName': 'Fake store',
          'status': 'READY',
        };
      case 'getDeviceInfo':
        return {'brand': 'PAX', 'model': 'A35', 'serialNumber': serialNumber};
      case 'setConfig':
        return null;
      case 'pair':
        if (params['serialNumber'] != serialNumber) throw const _RpcError(103);
        _deviceStatus = 'PAIRING';
        return null;
      case 'authenticate':
        if (_deviceStatus != 'PAIRING') throw const _RpcError(201);
        if (params['otp'] != otp) throw const _RpcError(103);
        _deviceStatus = 'IDLE';
        return {'apiKey': issuedKey};
      case 'cancel':
        if (_cardWait == null || params['referenceId'] != _waitingRef) {
          throw const _RpcError(201);
        }
        _cancelled = true;
        _cardWait!.complete();
        return null;
      case 'getTransaction':
        if (_deviceStatus != 'IDLE') throw const _RpcError(201);
        final txn = journal[params['lookupValue']];
        if (txn == null) throw const _RpcError(302);
        return {
          'transactionResult': txn['transactionStatus'] == 'DECLINED'
              ? 'HOST_ERROR'
              : 'OK',
          'transaction': txn,
        };
      case 'startTransaction':
        return switch (params['transactionType']) {
          'SALE' => _sale(params),
          'VOID' => _void(params),
          _ => throw const _RpcError(103),
        };
    }
    throw const _RpcError(-32601);
  }

  Future<Map<String, dynamic>> _sale(Map<String, dynamic> params) async {
    if (_deviceStatus != 'IDLE') throw const _RpcError(201);
    final ref = params['referenceId'] as String;
    if (journal.containsKey(ref)) throw const _RpcError(303);
    _deviceStatus = 'TRANSACTION';
    _emitNotification('WAITING_FOR_CARD');
    _cancelled = false;
    _waitingRef = ref;
    _cardWait = Completer<void>();
    final waited = Future<void>.delayed(cardDelay);
    await Future.any([waited, _cardWait!.future]);
    _cardWait = null;
    _waitingRef = null;
    try {
      if (_cancelled) {
        journal[ref] = _transaction(params, 'DECLINED');
        return {
          'result': 'CANCELED',
          'commandStatus': 'COMPLETED',
          'transaction': journal[ref],
        };
      }
      switch (nextSale) {
        case FakeSaleOutcome.timeout:
          return {'result': 'TIMEOUT', 'commandStatus': 'COMPLETED'};
        case FakeSaleOutcome.generalError:
          return {'result': 'GENERAL_ERROR', 'commandStatus': 'COMPLETED'};
        case FakeSaleOutcome.decline:
          await _notify('CARD_DETECTED');
          await _notify('AUTHORIZATION_STARTED');
          journal[ref] = {
            ..._transaction(params, 'DECLINED'),
            'hostErrorCode': 4,
            'hostErrorMessage': 'סירוב בחברת האשראי',
          };
          return {
            'result': 'HOST_ERROR',
            'commandStatus': 'COMPLETED',
            'transaction': journal[ref],
          };
        case FakeSaleOutcome.approve:
        case FakeSaleOutcome.chargeThenDropConnection:
          await _notify('CARD_DETECTED');
          await _notify('AUTHORIZATION_STARTED');
          journal[ref] = _transaction(params, 'CAPTURED');
          if (nextSale == FakeSaleOutcome.chargeThenDropConnection) {
            dropConnection();
            throw const SynqpayNoResponseException('connection lost');
          }
          return {
            'result': 'OK',
            'commandStatus': 'COMPLETED',
            'transaction': journal[ref],
          };
      }
    } finally {
      _deviceStatus = 'IDLE';
    }
  }

  Map<String, dynamic> _void(Map<String, dynamic> params) {
    final ref = params['referenceId'] as String;
    final txn = journal[ref];
    if (txn == null) throw const _RpcError(302);
    if (txn['transactionStatus'] != 'CAPTURED') throw const _RpcError(304);
    txn['transactionStatus'] = 'VOIDED';
    return {
      'result': 'OK',
      'commandStatus': 'COMPLETED',
      'transaction': {...txn, 'transactionType': 'SALE'},
    };
  }

  /// The request's credit terms as the terminal reports them on the
  /// transaction: an installments split divides the amount equally, the
  /// remainder added to the first payment.
  static Map<String, dynamic> _creditTerms(Map<String, dynamic> params) {
    final terms = params['creditTerms'] as String? ?? 'REGULAR';
    switch (terms) {
      case 'INSTALLMENTS':
        final others = params['noOtherInstallmentPayments'] as int;
        final amount = params['amount'] as int;
        final other = amount ~/ (others + 1);
        return {
          'creditTerms': terms,
          'noOtherInstallmentPayments': others,
          'firstPayment': amount - other * others,
          'otherPayment': other,
          'paymentLinkedTo': 'NONE',
        };
      case 'CREDIT':
        return {
          'creditTerms': terms,
          'noCreditPayments': params['noCreditPayments'],
          'paymentLinkedTo': 'NONE',
        };
      default:
        return {'creditTerms': terms};
    }
  }

  Map<String, dynamic> _transaction(
    Map<String, dynamic> params,
    String status,
  ) {
    final uid = '2412011755320881198${(7000 + _uid++).toString()}';
    return {
      'transactionStatus': status,
      'transactionTime': '2026-12-09T12:00:00.000+02:00',
      'referenceId': params['referenceId'],
      'terminalId': '0881198',
      'appVersion': '1.8.5',
      'transactionType': 'SALE',
      'amount': params['amount'],
      'totalAmount': params['amount'],
      'tipAmount': 0,
      'currency': params['currency'],
      'transactionId': uid,
      if (status == 'CAPTURED') 'authorizationNumber': '0792200',
      'rrn': '957179218   ',
      'systemTraceNumber': '01001001',
      'cardName': 'ויזה רגיל',
      'maskedPan': '458008XXXXXX3303',
      'panSuffix': '3303',
      'terminalNo': 1,
      // The credit terms as asked, echoed the way the terminal reports them.
      ..._creditTerms(params),
      'panEntryMode': 'CONTACTLESS',
      'acquirer': 7,
      'acquirerName': 'קארדקום',
      'issuer': 2,
      'issuerName': 'כאל',
      'brand': 2,
      'brandName': 'ויזה',
      'isClub': false,
      'isPrepaid': false,
      'cardHolderReceipt': {
        'language': 'HEBREW',
        'fields': [
          {'id': 'POS_NUM', 'key': 'מס מסוף', 'value': '0881198'},
          {'id': 'UID', 'key': 'UID', 'value': uid},
          {'id': 'CARD_NUMBER', 'key': 'מס כרטיס', 'value': 'XXXXXXXXXXXX3303'},
          {'id': 'VERIFIED_BY_PIN', 'key': 'Verified by PIN'},
        ],
      },
      'merchantReceipt': {
        'fields': [
          {'id': 'CARD_NUMBER', 'key': 'מס כרטיס', 'value': '458008XXXXXX3303'},
        ],
      },
    };
  }

  /// A notification, then a beat before the terminal goes on (the real one
  /// takes seconds between card read, PIN and authorization).
  Future<void> _notify(String type) async {
    _emitNotification(type);
    await Future<void>.delayed(Duration.zero);
  }

  void _emitNotification(String type) => _events.add(
    SynqpayNotificationEvent(
      jsonEncode({
        'jsonrpc': '2.0',
        'method': 'transactionEvent',
        'params': {'type': type},
      }),
    ),
  );
}

class _RpcError implements Exception {
  const _RpcError(this.code);
  final int code;
  String get message => 'error $code';
}
