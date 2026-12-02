import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../features/auth/data/auth_controller.dart';
import '../../features/auth/data/auth_service.dart';
import '../config/app_config.dart';
import '../logging/app_logger.dart';

final _log = AppLogger.instance;

/// Shared tenant-aware authenticated HTTP client for group/catalog calls.
final authedApiClientProvider = Provider<AuthedApiClient>((ref) {
  return AuthedApiClient(authService: ref.read(authServiceProvider));
});

/// Tenant-aware authenticated HTTP helper for group/catalog API calls.
///
/// - [get] attaches a `Bearer` token (read from [AuthService]) and injects the
///   tenant slug into the URL path (path-based multi-tenant routing).
/// - [downloadFileToTempStreaming] streams a presigned S3 URL to a temp file
///   with NO auth header and NO slug (authentication is embedded in the URL).
///
/// The slug is passed per call (not stored globally) to keep this stateless.
class AuthedApiClient {
  AuthedApiClient({required AuthService authService, http.Client? client})
      : _authService = authService,
        _client = client ?? http.Client();

  final AuthService _authService;
  final http.Client _client;

  /// Endpoints that must NOT get the tenant slug prepended.
  static const List<String> _excludedEndpoints = [
    'v1/tenants',
    'auth/token',
    'v1/users/me',
  ];

  static bool _isExcluded(String url) =>
      _excludedEndpoints.any((e) => url.contains(e));

  /// Injects [tenantSlug] into the URL path, e.g.
  /// `http://host:8000/v1/groups/` → `http://host:8000/elsrad/v1/groups/`.
  /// Returns the URL unchanged when the slug is null/empty or the endpoint is
  /// excluded.
  static String buildTenantUrl(String url, String? tenantSlug) {
    if (tenantSlug == null || tenantSlug.isEmpty || _isExcluded(url)) {
      return url;
    }
    try {
      final uri = Uri.parse(url);
      return uri.replace(path: '/$tenantSlug${uri.path}').toString();
    } catch (e) {
      _log.w('buildTenantUrl failed for $url: $e');
      return url;
    }
  }

  /// Build request headers. [tokenOverride] forces a specific bearer token
  /// (used on a post-refresh retry); otherwise the stored access token is read.
  Future<Map<String, String>> _headers({String? tokenOverride}) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    final access =
        tokenOverride ?? (await _authService.readToken())?.accessToken;
    if (access != null && access.isNotEmpty) {
      headers['Authorization'] = 'Bearer $access';
    }
    return headers;
  }

  /// Authenticated GET with transparent refresh-on-401. [path] is a relative
  /// API path (joined with the base URL via [AppConfig.apiUrl]) or an absolute
  /// URL.
  ///
  /// On a 401 the stored refresh token is used to mint a fresh access token
  /// (once, single-flight via [AuthService.refreshAccessToken]) and the request
  /// is retried a single time. If the refresh fails the session is ended by
  /// [AuthService] and the original 401 is returned so the caller still sees it.
  Future<http.Response> get(
    String path, {
    String? tenantSlug,
    Duration? timeout,
  }) async {
    final base = path.startsWith('http') ? path : AppConfig.apiUrl(path);
    final url = buildTenantUrl(base, tenantSlug);
    final uri = Uri.parse(url);
    final effectiveTimeout = timeout ?? AppConfig.apiTimeout;

    _log.d('GET $url');
    final response = await _client
        .get(uri, headers: await _headers())
        .timeout(effectiveTimeout);

    if (response.statusCode != 401) return response;

    _log.i('GET $url → 401; attempting token refresh + retry');
    final refreshed = await _authService.refreshAccessToken();
    if (refreshed == null) return response; // refresh failed → surface the 401

    return _client
        .get(uri, headers: await _headers(tokenOverride: refreshed.accessToken))
        .timeout(effectiveTimeout);
  }

  /// Authenticated JSON POST with the same transparent refresh-on-401 as [get].
  /// [body] is JSON-encoded.
  Future<http.Response> post(
    String path, {
    required Object body,
    String? tenantSlug,
    Duration? timeout,
  }) async {
    final base = path.startsWith('http') ? path : AppConfig.apiUrl(path);
    final uri = Uri.parse(buildTenantUrl(base, tenantSlug));
    final effectiveTimeout = timeout ?? AppConfig.apiTimeout;
    final encoded = jsonEncode(body);

    _log.d('POST ${uri.path}');
    final response = await _client
        .post(uri, headers: await _headers(), body: encoded)
        .timeout(effectiveTimeout);

    if (response.statusCode != 401) return response;

    _log.i('POST ${uri.path} → 401; attempting token refresh + retry');
    final refreshed = await _authService.refreshAccessToken();
    if (refreshed == null) return response;

    return _client
        .post(
          uri,
          headers: await _headers(tokenOverride: refreshed.accessToken),
          body: encoded,
        )
        .timeout(effectiveTimeout);
  }

  /// Downloads a file directly to disk via streaming — no full-memory buffering.
  ///
  /// For presigned S3 URLs: skips auth headers and tenant slug since auth is
  /// embedded in the URL query parameters. [expectedFileSize] is used for
  /// accurate progress when the response Content-Length is unavailable.
  Future<String> downloadFileToTempStreaming(
    String url, {
    String? fileName,
    int? expectedFileSize,
    Duration? timeout,
    void Function(int received, int total)? onProgress,
  }) async {
    final request = http.Request('GET', Uri.parse(url));
    // No auth headers — presigned S3 URLs authenticate via query params.

    final streamedResponse = await request
        .send()
        .timeout(timeout ?? const Duration(minutes: 10));

    if (streamedResponse.statusCode != 200) {
      throw Exception('Download failed: HTTP ${streamedResponse.statusCode}');
    }

    final total = expectedFileSize ?? streamedResponse.contentLength ?? 0;
    final tempDir = Directory.systemTemp;
    final file = File('${tempDir.path}/${fileName ?? 'download.tmp'}');
    final sink = file.openWrite();

    var received = 0;
    await for (final chunk in streamedResponse.stream) {
      sink.add(chunk);
      received += chunk.length;
      onProgress?.call(received, total);
    }

    await sink.flush();
    await sink.close();

    return file.path;
  }
}
