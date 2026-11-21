import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk/src/features/erp/data/otech/otech_api_client.dart';
import 'package:kiosk/src/features/erp/domain/erp_failure.dart';

void main() {
  late List<http.Request> sent;

  OtechApiClient client(
    FutureOr<http.Response> Function(http.Request) handler, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    sent = [];
    return OtechApiClient(
      baseUri: Uri.parse('https://api.otech.co.il:21443/webservice'),
      username: 'kiosk-user',
      password: 's3cret',
      timeout: timeout,
      client: MockClient((req) async {
        sent.add(req);
        return handler(req);
      }),
    );
  }

  http.Response json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Matcher failsWith(ErpFailureKind kind) => throwsA(
      isA<ErpException>().having((e) => e.kind, 'kind', kind));

  test('saveSale posts JSON with injected credentials, returns the doc no.',
      () async {
    final c = client((_) => json({
          'ErrorMessagesShva': null,
          'ErrorMessage': '',
          'SucceededMessage': '201000410',
          'HasError': false,
        }));
    final doc = await c.saveSale({'CreditPaid': true});
    expect(doc, '201000410');

    final req = sent.single;
    expect(req.method, 'POST');
    expect(req.url.toString(),
        'https://api.otech.co.il:21443/webservice/Savesale');
    expect(req.url.query, isEmpty, reason: 'credentials never in the URL');
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    expect(body['UserName'], 'kiosk-user');
    expect(body['Password'], 's3cret');
    expect(body['CreditPaid'], isTrue);
  });

  test('HasError "Login to POS Failed" is a config failure', () {
    final c = client((_) => json({
          'HasError': true,
          'ErrorMessage': 'Login to POS Failed - Wrong user or password',
        }));
    expect(c.saveSale({}), failsWith(ErpFailureKind.config));
  });

  test('HasError with a validation message is a data failure', () {
    final c = client((_) => json({
          'HasError': true,
          'ErrorMessage': 'itm_parit: ZZZ does not exists in parit table',
        }));
    expect(c.saveSale({}), failsWith(ErpFailureKind.data));
  });

  test('error classification', () {
    expect(OtechApiClient.classifyErrorMessage('Login to POS Failed - Expired'),
        ErpFailureKind.config);
    expect(OtechApiClient.classifyErrorMessage('doc_asm already exists'),
        ErpFailureKind.duplicate);
    expect(
        OtechApiClient.classifyErrorMessage('Doc_asm: 123 does not exists'),
        ErpFailureKind.data);
    expect(OtechApiClient.classifyErrorMessage('Items list is Empty'),
        ErpFailureKind.data);
  });

  test('5xx, 429 and malformed bodies are transient; 401 is config', () {
    expect(client((_) => http.Response('oops', 503)).saveSale({}),
        failsWith(ErpFailureKind.transient));
    expect(client((_) => http.Response('slow down', 429)).saveSale({}),
        failsWith(ErpFailureKind.transient));
    expect(client((_) => http.Response('<html>', 200)).saveSale({}),
        failsWith(ErpFailureKind.transient));
    expect(client((_) => http.Response('', 401)).saveSale({}),
        failsWith(ErpFailureKind.config));
  });

  test('network errors and timeouts are transient', () async {
    expect(
      client((_) => throw const SocketException('unreachable')).saveSale({}),
      failsWith(ErpFailureKind.transient),
    );
    final slow = client(
      (_) => Future.delayed(const Duration(milliseconds: 200), () => json({})),
      timeout: const Duration(milliseconds: 20),
    );
    expect(slow.saveSale({}), failsWith(ErpFailureKind.transient));
  });

  test('success without a document number is not treated as posted', () {
    final c = client((_) => json({'HasError': false, 'SucceededMessage': ''}));
    expect(c.saveSale({}), failsWith(ErpFailureKind.transient));
  });

  test('sendInvoice sends an SMS request for the document', () async {
    final c = client((_) => json({
          'HasError': false,
          'SucceededMessage': 'Mail or SMS send successfully.',
        }));
    await c.sendInvoice(docNum: '201000411', docSug: 'E', phone: '0505588585');
    final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
    expect(sent.single.url.path, '/webservice/SendInvoiceToEmail');
    expect(body['type'], 'sms');
    expect(body['phone'], '0505588585');
    expect(body.containsKey('address'), isFalse);
    expect(body['DocNum'], '201000411');
    expect(body['copy'], isFalse);
  });

  test('findDocumentsByReference filters GetInvoiceList on doc_asm', () async {
    final c = client((_) => json({
          'HasError': false,
          'DocList': [
            {'doc_num': 80200028, 'doc_asm': 'K05260802000001'},
            {'doc_num': 80200029, 'doc_asm': 'OTHER'},
          ],
        }));
    final found = await c.findDocumentsByReference(
      reference: 'K05260802000001',
      docSug: 'E',
      from: DateTime(2026, 8, 1),
      to: DateTime(2026, 8, 3),
    );
    expect(found, ['80200028']);
    final req = sent.single;
    expect(req.method, 'GET');
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    expect(body['DocSug'], 'E');
    expect(body['FromDate'], '2026-08-01T00:00:00');
    expect(body['Filters'], [
      {
        'Field': 'doc_asm',
        'Value': 'K05260802000001',
        'Type': 'varchar',
        'Comparison': 'equal',
      },
    ]);
  });
}
