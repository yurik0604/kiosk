import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../../core/logging/app_logger.dart';
import '../../domain/erp_failure.dart';

final _log = AppLogger.instance;

/// Low-level client for the OTECH JSON web-service
/// (`https://api.otech.co.il:21443/webservice/<Function>`).
///
/// Every OTECH call authenticates with `UserName` + `Password` inside the
/// request, and every response is an envelope with `HasError`,
/// `ErrorMessage` and `SucceededMessage`. This class:
/// - injects the credentials at send time (callers never handle them);
/// - classifies every failure into an [ErpFailureKind] ([classifyErrorMessage]);
/// - NEVER logs request bodies, URLs with query strings, or credentials — only
///   the function name, HTTP status, and elapsed time.
class OtechApiClient {
  OtechApiClient({
    required Uri baseUri,
    required String username,
    required String password,
    required Duration timeout,
    http.Client? client,
  }) : _baseUri = baseUri,
       _username = username,
       _password = password,
       _timeout = timeout,
       _client = client ?? http.Client();

  final Uri _baseUri;
  final String _username;
  final String _password;
  final Duration _timeout;
  final http.Client _client;

  /// `POST Savesale` (spec §3.22). Returns the OTECH document number
  /// (`SucceededMessage`).
  Future<String> saveSale(Map<String, dynamic> command) async {
    final body = await _send('Savesale', 'POST', command);
    final docNumber = (body['SucceededMessage'] as Object?)?.toString().trim();
    if (docNumber == null || docNumber.isEmpty) {
      throw const ErpException(
        ErpFailureKind.transient,
        'Savesale: success without a document number',
      );
    }
    return docNumber;
  }

  /// `POST SendInvoiceToEmail` (spec §3.23) — sends document [docNum] of type
  /// [docSug] by SMS ([phone]) or mail ([email]). Returns OTECH's confirmation
  /// message (contains the PDF link).
  Future<String> sendInvoice({
    required String docNum,
    required String docSug,
    String? phone,
    String? email,
    bool isClub = false,
    bool copy = false,
  }) async {
    assert(
      (phone == null) != (email == null),
      'Pass exactly one of phone/email',
    );
    final body = await _send('SendInvoiceToEmail', 'POST', {
      'DocNum': docNum,
      'DocSug': docSug,
      'type': phone != null ? 'sms' : 'mail',
      'address': ?email,
      'phone': ?phone,
      'isClub': isClub,
      'copy': copy,
    });
    return (body['SucceededMessage'] as Object?)?.toString() ?? '';
  }

  /// `GetInvoiceList` (spec §3.27) filtered on `doc_asm == reference` within
  /// [from]..[to]. Returns the matching document numbers. Used to resolve an
  /// unknown outcome / duplicate-reference reply after a SaveSale retry.
  ///
  /// The spec lists the call as GET with a JSON request body, so that is what
  /// is sent.
  Future<List<String>> findDocumentsByReference({
    required String reference,
    required String docSug,
    required DateTime from,
    required DateTime to,
  }) async {
    final body = await _send('GetInvoiceList', 'GET', {
      'FromDate': _localIso(from),
      'ToDate': _localIso(to),
      'DocSug': docSug,
      'WithPayment': false,
      'Filters': [
        {
          'Field': 'doc_asm',
          'Value': reference,
          'Type': 'varchar',
          'Comparison': 'equal',
        },
      ],
    });
    final list = body['DocList'];
    if (list is! List) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .where((d) => d['doc_asm']?.toString() == reference)
        .map((d) => d['doc_num']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .toList(growable: false);
  }

  void close() => _client.close();

  // --- Transport --------------------------------------------------------------

  Future<Map<String, dynamic>> _send(
    String function,
    String method,
    Map<String, dynamic> payload,
  ) async {
    final uri = _baseUri.replace(
      pathSegments: [
        ..._baseUri.pathSegments.where((s) => s.isNotEmpty),
        function,
      ],
    );
    final request = http.Request(method, uri)
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..headers['Accept'] = 'application/json'
      ..body = jsonEncode({
        ...payload,
        'UserName': _username,
        'Password': _password,
      });

    final stopwatch = Stopwatch()..start();
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(_timeout),
      ).timeout(_timeout);
    } on TimeoutException {
      _log.w('OTECH $function: timeout after ${_timeout.inSeconds}s');
      throw ErpException(ErpFailureKind.transient, '$function: timeout');
    } on SocketException catch (e) {
      _log.w(
        'OTECH $function: network error (${e.osError?.message ?? e.message})',
      );
      throw ErpException(ErpFailureKind.transient, '$function: network error');
    } on http.ClientException catch (e) {
      _log.w('OTECH $function: client error (${e.message})');
      throw ErpException(ErpFailureKind.transient, '$function: ${e.message}');
    } on HandshakeException {
      _log.w('OTECH $function: TLS handshake failed');
      throw ErpException(
        ErpFailureKind.transient,
        '$function: TLS handshake failed',
      );
    }
    stopwatch.stop();
    _log.i(
      'OTECH $function: HTTP ${response.statusCode} '
      'in ${stopwatch.elapsedMilliseconds}ms',
    );

    final status = response.statusCode;
    if (status == 401 || status == 403) {
      throw ErpException(ErpFailureKind.config, '$function: HTTP $status');
    }
    if (status == 408 || status == 429 || status >= 500) {
      throw ErpException(ErpFailureKind.transient, '$function: HTTP $status');
    }
    if (status < 200 || status >= 300) {
      throw ErpException(ErpFailureKind.data, '$function: HTTP $status');
    }

    final Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      body = decoded;
    } on FormatException {
      throw ErpException(
        ErpFailureKind.transient,
        '$function: unparsable response',
      );
    }

    if (body['HasError'] == true) {
      final message =
          (body['ErrorMessage'] as Object?)?.toString().trim() ?? '';
      final shva = body['ErrorMessagesShva'];
      final detail = shva is List && shva.isNotEmpty
          ? '$message ${jsonEncode(shva)}'.trim()
          : message;
      final kind = classifyErrorMessage(message);
      _log.w('OTECH $function: rejected (${kind.name}): $detail');
      throw ErpException(kind, detail.isEmpty ? '$function: error' : detail);
    }
    return body;
  }

  /// Maps an OTECH `ErrorMessage` (spec §4, error appendix) to a failure kind.
  static ErpFailureKind classifyErrorMessage(String message) {
    final m = message.toLowerCase();
    if (m.contains('login to pos failed')) return ErpFailureKind.config;
    // Duplicate reference under UniqueDocAsm. The exact wording isn't in the
    // spec's appendix, so match the reference field plus a uniqueness word.
    if (m.contains('doc_asm') &&
        (m.contains('already') ||
            m.contains('exist') ||
            m.contains('unique') ||
            m.contains('duplicate'))) {
      // "Doc_asm: X does not exists" is GetOrderStatus's not-found message.
      if (!m.contains('not exist')) return ErpFailureKind.duplicate;
    }
    return ErpFailureKind.data;
  }

  /// OTECH filter dates are local wall-clock without an offset
  /// (`2024-01-01T00:00:00`).
  static String _localIso(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year.toString().padLeft(4, '0')}-${two(l.month)}-${two(l.day)}'
        'T${two(l.hour)}:${two(l.minute)}:${two(l.second)}';
  }
}
