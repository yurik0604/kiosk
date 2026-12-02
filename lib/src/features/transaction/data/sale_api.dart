import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';
import '../../../core/network/authed_api_client.dart';
import '../../erp/domain/erp_sync_status.dart';

/// How a call to the backend's sales API ended — decides the outbox retry.
enum SaleApiOutcome {
  /// 2xx: the backend has the sale (created or updated).
  ok,

  /// Network / timeout / 5xx / 429: send again later.
  transient,

  /// Auth or kiosk assignment problem (401 after refresh, 403, 404): not the
  /// sale's fault — retried slowly until the device is fixed.
  config,

  /// The backend refused the report (400 validation, 409 another kiosk's
  /// sale): resending the same report cannot succeed.
  rejected,
}

/// The backend's view of a reported sale (`SaleStatusSerializer`).
class SaleRemoteState {
  const SaleRemoteState({
    required this.erpStatus,
    this.invoiceNumber,
    this.erpLastError,
    this.erpPostedAt,
    this.invoiceSmsStatus,
  });

  final ErpSyncStatus erpStatus;

  /// The ERP's invoice number, once it is known.
  final String? invoiceNumber;
  final String? erpLastError;
  final DateTime? erpPostedAt;
  final String? invoiceSmsStatus;

  factory SaleRemoteState.fromJson(Map<String, dynamic> json) {
    final erp = json['erp'] is Map<String, dynamic>
        ? json['erp'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final sms = json['invoice_sms'] is Map<String, dynamic>
        ? json['invoice_sms'] as Map<String, dynamic>
        : const <String, dynamic>{};
    String? text(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    return SaleRemoteState(
      erpStatus: switch (erp['status']) {
        'pending' => ErpSyncStatus.pending,
        'posted' => ErpSyncStatus.posted,
        'failed' => ErpSyncStatus.failed,
        _ => ErpSyncStatus.notRequired,
      },
      invoiceNumber: text(erp['invoice_number']),
      erpLastError: text(erp['error']),
      erpPostedAt: erp['status'] == 'posted'
          ? DateTime.tryParse(erp['finished_at']?.toString() ?? '')
          : null,
      invoiceSmsStatus: text(sms['status']),
    );
  }
}

class SaleApiResult {
  const SaleApiResult(this.outcome, {this.state, this.message});

  final SaleApiOutcome outcome;
  final SaleRemoteState? state;
  final String? message;

  bool get isOk => outcome == SaleApiOutcome.ok;
}

/// The kiosk's side of the backend sales API.
abstract interface class SaleApi {
  /// Reports a sale (idempotent on its uuid). The backend tells the ERP in the
  /// background: ask [status] for the invoice number.
  Future<SaleApiResult> report(Map<String, dynamic> payload);

  /// The backend's current state of a reported sale.
  Future<SaleApiResult> status(String uuid);
}

/// [SaleApi] over the tenant-aware [AuthedApiClient].
class HttpSaleApi implements SaleApi {
  HttpSaleApi({
    required AuthedApiClient client,
    required String? Function() tenantSlug,
  }) : _client = client,
       _tenantSlug = tenantSlug;

  final AuthedApiClient _client;
  final String? Function() _tenantSlug;

  @override
  Future<SaleApiResult> report(Map<String, dynamic> payload) => _call(
    () => _client.post(
      AppConfig.kioskSalesEndpoint,
      body: payload,
      tenantSlug: _tenantSlug(),
    ),
  );

  @override
  Future<SaleApiResult> status(String uuid) => _call(
    () => _client.get(
      AppConfig.kioskSaleStatusEndpoint(uuid),
      tenantSlug: _tenantSlug(),
    ),
  );

  Future<SaleApiResult> _call(Future<http.Response> Function() send) async {
    final http.Response response;
    try {
      response = await send();
    } on TimeoutException {
      return const SaleApiResult(SaleApiOutcome.transient, message: 'timeout');
    } on SocketException catch (e) {
      return SaleApiResult(SaleApiOutcome.transient, message: e.message);
    } on http.ClientException catch (e) {
      return SaleApiResult(SaleApiOutcome.transient, message: e.message);
    } on Exception catch (e) {
      // E.g. a TLS handshake failure: nothing is known, so send again later.
      return SaleApiResult(SaleApiOutcome.transient, message: '$e');
    }
    return classify(response.statusCode, response.body);
  }

  /// Maps an HTTP reply to a [SaleApiResult].
  static SaleApiResult classify(int status, String body) {
    if (status >= 200 && status < 300) {
      try {
        final json = jsonDecode(body);
        if (json is Map<String, dynamic>) {
          return SaleApiResult(
            SaleApiOutcome.ok,
            state: SaleRemoteState.fromJson(json),
          );
        }
      } on FormatException {
        // Fall through: an unreadable 2xx is retried.
      }
      return const SaleApiResult(
        SaleApiOutcome.transient,
        message: 'unreadable response',
      );
    }
    final detail = body.length > 500 ? body.substring(0, 500) : body;
    if (status == 400 || status == 409 || status == 422) {
      return SaleApiResult(
        SaleApiOutcome.rejected,
        message: 'HTTP $status: $detail',
      );
    }
    if (status == 401 || status == 403 || status == 404) {
      return SaleApiResult(SaleApiOutcome.config, message: 'HTTP $status');
    }
    return SaleApiResult(SaleApiOutcome.transient, message: 'HTTP $status');
  }
}
