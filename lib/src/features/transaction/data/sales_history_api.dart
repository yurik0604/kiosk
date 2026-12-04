import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';
import '../../../core/network/authed_api_client.dart';
import '../../auth/data/auth_controller.dart';
import '../domain/remote_sale.dart';

final salesHistoryApiProvider = Provider<SalesHistoryApi>((ref) {
  return SalesHistoryApi(
    get: (path) => ref
        .read(authedApiClientProvider)
        .get(
          path,
          tenantSlug: ref.read(authControllerProvider).user?.tenantSlug,
        ),
  );
});

/// The backend could not answer (no network, server error, no access).
class SalesHistoryException implements Exception {
  const SalesHistoryException(this.message, {this.statusCode});

  final String message;

  /// The HTTP status the server answered with; null when it never answered.
  final int? statusCode;

  /// The server answered, but refused this login (401 / 403).
  bool get refused => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}

/// Reads this kiosk's sales from the backend (`GET /v1/sales/`). A kiosk's
/// login sees only its own kiosk's sales there. The kiosk deletes a sale once
/// the backend has it, so this is where staff find every sent sale.
class SalesHistoryApi {
  SalesHistoryApi({required Future<http.Response> Function(String path) get})
    : _get = get;

  final Future<http.Response> Function(String path) _get;

  /// How far back a search looks (the backend allows at most a year per
  /// request). Without a search the backend lists the last 30 days.
  static const searchPeriod = Duration(days: 365);

  /// One page of sales, newest first. [search] matches the receipt number,
  /// phone or uuid — or, with [byEpc], a sold tag's EPC. Pass the previous
  /// page's [RemoteSalePage.nextCursor] as [cursor] for the next page.
  Future<RemoteSalePage> list({
    String search = '',
    bool byEpc = false,
    String? cursor,
    DateTime? now,
  }) async {
    final term = search.trim();
    final query = <String, String>{
      if (term.isNotEmpty) byEpc ? 'epc' : 'search': term,
      if (term.isNotEmpty)
        'approved_at_gte': (now ?? DateTime.now())
            .toUtc()
            .subtract(searchPeriod)
            .toIso8601String(),
      'cursor': ?cursor,
    };
    final json = await _getJson(
      Uri(path: AppConfig.salesEndpoint, queryParameters: query).toString(),
    );
    final results = json['results'];
    return RemoteSalePage(
      items: results is List
          ? results
                .whereType<Map<String, dynamic>>()
                .map(RemoteSale.fromJson)
                .toList()
          : const [],
      nextCursor: _cursorOf(json['next']),
    );
  }

  /// One sale with its items and payments.
  Future<RemoteSaleDetail> detail(int id) async =>
      RemoteSaleDetail.fromJson(await _getJson(AppConfig.saleEndpoint(id)));

  Future<Map<String, dynamic>> _getJson(String path) async {
    final http.Response response;
    try {
      response = await _get(path);
    } on TimeoutException {
      throw const SalesHistoryException('The server did not answer in time.');
    } on Exception catch (e) {
      throw SalesHistoryException('Could not reach the server ($e).');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SalesHistoryException(
        'The server answered HTTP ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }
    try {
      final json = jsonDecode(response.body);
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      // Fall through.
    }
    throw const SalesHistoryException('The server sent an unreadable answer.');
  }

  /// The `cursor` of the backend's `next` link. Only the cursor is kept: the
  /// link already holds the tenant prefix, which the client adds itself.
  static String? _cursorOf(Object? next) {
    if (next is! String || next.isEmpty) return null;
    return Uri.tryParse(next)?.queryParameters['cursor'];
  }
}
