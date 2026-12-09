import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_http_transport.dart';
import 'package:kiosk/src/features/checkout/data/synqpay/synqpay_transport.dart';

/// Records configure / send calls; answers sends with [reply].
class _RecordingTransport implements SynqpayTransport {
  _RecordingTransport(this.reply);

  final String reply;
  final List<SynqpayEndpoint> configured = [];
  int closed = 0;
  final _events = StreamController<SynqpayLinkEvent>.broadcast();

  @override
  Stream<SynqpayLinkEvent> get events => _events.stream;

  @override
  Future<void> configure(SynqpayEndpoint endpoint) async =>
      configured.add(endpoint);

  @override
  Future<bool> isConnected() async => configured.isNotEmpty;

  @override
  Future<String> send(String json) async => reply;

  @override
  Future<void> close() async => closed++;
}

void main() {
  group('HttpSynqpayTransport', () {
    late HttpServer server;
    late HttpSynqpayTransport transport;
    late Future<void> Function(HttpRequest request) handle;
    final requests = <({Map<String, String> headers, String body})>[];

    setUp(() async {
      requests.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = await utf8.decodeStream(request);
        requests.add((
          headers: {
            'api-key': request.headers.value('api-key') ?? '',
            'content-type': request.headers.contentType?.mimeType ?? '',
            'charset': request.headers.contentType?.charset ?? '',
            'content-length': '${request.headers.contentLength}',
            'chunked': '${request.headers.chunkedTransferEncoding}',
          },
          body: body,
        ));
        await handle(request);
      });
      transport = HttpSynqpayTransport(rootCa: () async => const []);
    });

    tearDown(() async {
      await transport.close();
      await server.close(force: true);
    });

    Future<void> configure({String apiKey = 'abcd1234'}) => transport.configure(
      SynqpayEndpoint(
        host: '127.0.0.1',
        tls: false,
        port: server.port,
        apiKey: apiKey,
      ),
    );

    test('posts the JSON-RPC with the key and a fixed length', () async {
      handle = (r) async {
        r.response.write('{"jsonrpc":"2.0","id":"1","result":null}');
        await r.response.close();
      };
      await configure();
      const json = '{"jsonrpc":"2.0","id":"1","method":"getStatus"}';

      expect(await transport.send(json), contains('"result"'));
      final sent = requests.single;
      expect(sent.body, json);
      expect(sent.headers['api-key'], 'abcd1234');
      expect(sent.headers['content-type'], 'application/json');
      expect(sent.headers['charset'], 'utf-8');
      expect(sent.headers['content-length'], '${utf8.encode(json).length}');
      expect(sent.headers['chunked'], 'false');
    });

    test('pairing calls go without a key', () async {
      handle = (r) async {
        r.response.write('{"jsonrpc":"2.0","id":"1","result":null}');
        await r.response.close();
      };
      await configure(apiKey: '');
      await transport.send('{}');

      expect(requests.single.headers['api-key'], '');
    });

    test('401 is "not sent" (the terminal processed nothing)', () async {
      handle = (r) async {
        r.response.statusCode = HttpStatus.unauthorized;
        await r.response.close();
      };
      await configure();

      await expectLater(
        transport.send('{}'),
        throwsA(isA<SynqpayNotSentException>()),
      );
    });

    test('an unreachable terminal is "not sent"', () async {
      final port = server.port;
      await server.close(force: true);
      await transport.configure(
        SynqpayEndpoint(host: '127.0.0.1', tls: false, port: port),
      );

      await expectLater(
        transport.send('{}'),
        throwsA(isA<SynqpayNotSentException>()),
      );
    });

    test('a connection dropped after the request is "no response"', () async {
      handle = (r) async {
        final socket = await r.response.detachSocket(writeHeaders: false);
        await socket.close();
      };
      await configure();

      await expectLater(
        transport.send('{}'),
        throwsA(isA<SynqpayNoResponseException>()),
      );
    });
  });

  group('RoutingSynqpayTransport', () {
    test('HTTP(S) ports go to HTTP, the rest to the driver', () async {
      final http = _RecordingTransport('http');
      final driver = _RecordingTransport('driver');
      final routing = RoutingSynqpayTransport(http: http, driver: driver);

      await routing.configure(
        const SynqpayEndpoint(host: '192.168.68.57', port: 8443),
      );
      expect(await routing.send('{}'), 'http');

      await routing.configure(const SynqpayEndpoint(host: '192.168.68.57'));
      expect(await routing.send('{}'), 'driver');
      expect(http.closed, 1, reason: 'the previous transport is closed');
      expect(driver.configured.single.port, SynqpayEndpoint.tlsDriverPort);
    });

    test('nothing is sent before a terminal is configured', () async {
      final routing = RoutingSynqpayTransport(
        http: _RecordingTransport('http'),
        driver: _RecordingTransport('driver'),
      );

      await expectLater(
        routing.send('{}'),
        throwsA(isA<SynqpayNotSentException>()),
      );
    });
  });
}
