import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/auth_user.dart';
import '../domain/token_data.dart';
import 'secure_storage.dart';

final _log = AppLogger.instance;

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

class LoginResult {
  const LoginResult({required this.token, required this.user});
  final TokenData token;
  final AuthUser user;
}

class AuthService {
  /// Singleton. [AuthedApiClient], the Riverpod `authServiceProvider`, and any
  /// startup validation must share the SAME instance so they share one refresh
  /// single-flight lock and one [onSessionExpired] stream. Two instances would
  /// reintroduce the concurrent-refresh race (rotating refresh tokens
  /// invalidating each other) and split the expiry signal from its listener.
  factory AuthService({SecureStorage? storage, http.Client? httpClient}) {
    return _instance ??= AuthService._internal(
      storage: storage ?? SecureStorage(),
      httpClient: httpClient ?? http.Client(),
    );
  }

  AuthService._internal({
    required SecureStorage storage,
    required http.Client httpClient,
  })  : _storage = storage,
        _client = httpClient;

  static AuthService? _instance;

  final SecureStorage _storage;
  final http.Client _client;

  /// Broadcasts once when the session ends unrecoverably (refresh token dead /
  /// rejected). The auth controller listens to route the app back to login.
  /// Broadcast so late listeners are allowed; de-duplicated via
  /// [_sessionExpiredEmitted] so a burst of concurrent 401s forces one logout.
  final StreamController<void> _sessionExpiredController =
      StreamController<void>.broadcast();
  Stream<void> get onSessionExpired => _sessionExpiredController.stream;
  bool _sessionExpiredEmitted = false;

  /// Single-flight guard for [refreshAccessToken]: concurrent callers await the
  /// same in-flight refresh so only one `auth/token/refresh/` request is ever on
  /// the wire, preventing rotating-refresh-token races.
  Future<TokenData?>? _inFlightRefresh;

  Future<TokenData?> readToken() async {
    final raw = await _storage.read(AppConfig.tokenStorageKey);
    if (raw == null) return null;
    try {
      return TokenData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      await _storage.delete(AppConfig.tokenStorageKey);
      return null;
    }
  }

  Future<AuthUser?> readUser() async {
    final raw = await _storage.read(AppConfig.userStorageKey);
    if (raw == null) return null;
    try {
      return AuthUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      await _storage.delete(AppConfig.userStorageKey);
      return null;
    }
  }

  Future<void> _saveSession(TokenData token, AuthUser user) async {
    await saveToken(token);
    await _storage.write(
      AppConfig.userStorageKey,
      jsonEncode(user.toJson()),
    );
  }

  /// Persist [token] (from login or a refresh) and re-arm the one-shot expiry
  /// guard so a subsequent unrecoverable failure can signal again.
  Future<void> saveToken(TokenData token) async {
    await _storage.write(
      AppConfig.tokenStorageKey,
      jsonEncode(token.toJson()),
    );
    _sessionExpiredEmitted = false;
  }

  Future<void> clearSession() async {
    await _storage.delete(AppConfig.tokenStorageKey);
    await _storage.delete(AppConfig.userStorageKey);
  }

  /// Clear all persisted auth data and signal [onSessionExpired] exactly once
  /// per session. Call from any path that concludes the session is
  /// unrecoverable so the UI resets instead of stranding the user on an
  /// authenticated screen showing 401s.
  Future<void> _forceSessionEnd() async {
    await clearSession();
    if (!_sessionExpiredEmitted && !_sessionExpiredController.isClosed) {
      _sessionExpiredEmitted = true;
      _sessionExpiredController.add(null);
    }
  }

  Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final url = Uri.parse(AppConfig.apiUrl(AppConfig.loginEndpoint));
    _log.i('POST $url (email=$email)');

    final http.Response response;
    try {
      response = await _client
          .post(
            url,
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'email': email,
              'password': password,
            }),
          )
          .timeout(AppConfig.apiTimeout);
    } on TimeoutException catch (e, st) {
      _log.e('Login timeout', error: e, stackTrace: st);
      throw AuthException(
        'Connection timeout. Please check your network and try again.',
      );
    } on http.ClientException catch (e, st) {
      _log.e('Login network error: ${e.message}', error: e, stackTrace: st);
      throw AuthException(
        'Unable to reach the server. Please check your connection.',
      );
    } catch (e, st) {
      _log.e('Login unexpected error', error: e, stackTrace: st);
      rethrow;
    }

    _log.d('Login response: status=${response.statusCode} '
        'len=${response.contentLength ?? response.body.length} '
        'content-type=${response.headers['content-type']}');

    Map<String, dynamic>? body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (e) {
      _log.w('Login response not JSON: ${e.message} — '
          'body preview: ${_preview(response.body)}');
    }

    if (response.statusCode == 200 && body != null) {
      final token = TokenData.fromJson(body);
      if (token.isEmpty) {
        _log.e('Login 200 but token missing in body keys=${body.keys.toList()}');
        throw AuthException('Server returned an invalid login response.');
      }
      final userJson = body['user'];
      final user = userJson is Map<String, dynamic>
          ? AuthUser.fromJson(userJson)
          : AuthUser(
              id: 0,
              username: email,
              email: email,
            );
      await _saveSession(token, user);
      _log.i('Login OK for ${user.email}');
      return LoginResult(token: token, user: user);
    }

    if (response.statusCode == 401 || response.statusCode == 400) {
      final detail = body?['detail']?.toString() ??
          body?['error']?.toString() ??
          'Invalid email or password.';
      _log.w('Login rejected (${response.statusCode}): $detail');
      throw AuthException(detail);
    }

    _log.e('Login failed status=${response.statusCode} '
        'body=${_preview(response.body)}');
    throw AuthException(
      'Unable to sign in (status ${response.statusCode}). Please try again.',
    );
  }

  static String _preview(String body, {int max = 300}) =>
      body.length <= max ? body : '${body.substring(0, max)}…';

  /// Refresh the access token using the stored refresh token.
  ///
  /// Single-flight: concurrent callers (the API client on a 401, startup
  /// validation, …) share one in-flight refresh so only a single
  /// `auth/token/refresh/` request hits the server — without this, two
  /// concurrent refreshes could invalidate each other's rotating refresh token
  /// and cause a spurious logout.
  ///
  /// Returns the new [TokenData] on success, or null on failure. A 401/403 (the
  /// refresh token itself is dead) or a missing refresh token ends the session
  /// via [_forceSessionEnd]; transient failures (5xx, network, timeout) leave
  /// the stored tokens intact so a later request can retry.
  Future<TokenData?> refreshAccessToken() {
    return _inFlightRefresh ??=
        _performTokenRefresh().whenComplete(() => _inFlightRefresh = null);
  }

  Future<TokenData?> _performTokenRefresh() async {
    final current = await readToken();
    if (current == null || current.refreshToken.isEmpty) {
      _log.w('Token refresh: no refresh token available — ending session');
      await _forceSessionEnd();
      return null;
    }

    final url = Uri.parse(AppConfig.apiUrl(AppConfig.refreshEndpoint));
    _log.i('POST $url (token refresh)');
    final http.Response response;
    try {
      response = await _client
          .post(
            url,
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refresh': current.refreshToken}),
          )
          .timeout(AppConfig.apiTimeout);
    } on TimeoutException {
      _log.w('Token refresh: timeout (transient — keeping tokens)');
      return null;
    } on http.ClientException catch (e) {
      _log.w('Token refresh: network error ${e.message} (transient)');
      return null;
    } catch (e, st) {
      _log.e('Token refresh: unexpected error', error: e, stackTrace: st);
      return null;
    }

    if (response.statusCode == 200) {
      Map<String, dynamic>? body;
      try {
        body = jsonDecode(response.body) as Map<String, dynamic>;
      } on FormatException {
        _log.e('Token refresh: 200 but non-JSON body');
        return null;
      }
      // SimpleJWT returns a new `access` and (with rotation) a new `refresh`.
      // Preserve the existing refresh token when the response omits it.
      final refreshed = TokenData(
        accessToken: (body['access'] ?? body['token']) as String? ?? '',
        refreshToken: body['refresh'] as String? ?? current.refreshToken,
      );
      if (refreshed.isEmpty) {
        _log.e('Token refresh: 200 but no access token in body');
        return null;
      }
      await saveToken(refreshed);
      _log.i('Token refreshed successfully');
      return refreshed;
    }

    // 401/403 → the refresh token was rejected; the session is unrecoverable.
    // Other statuses (5xx, 429, …) are transient: keep tokens for a later retry.
    if (response.statusCode == 401 || response.statusCode == 403) {
      _log.w('Token refresh rejected (HTTP ${response.statusCode}) — '
          'ending session');
      await _forceSessionEnd();
    } else {
      _log.w('Token refresh failed (HTTP ${response.statusCode}, transient)');
    }
    return null;
  }

  /// Fetch the full current user from `/v1/users/me/` (Bearer auth, no tenant
  /// slug). This is the only source of `customer_group_ids` and `tenant_slug` —
  /// the login token response doesn't include them. On success the stored
  /// session user is updated so group/catalog init can resolve the group.
  ///
  /// Returns the fetched user, or null on any failure (non-fatal).
  Future<AuthUser?> fetchCurrentUser({bool isRetry = false}) async {
    final token = await readToken();
    if (token == null || token.isEmpty) return null;

    final url = Uri.parse(AppConfig.apiUrl(AppConfig.currentUserEndpoint));
    try {
      final response = await _client.get(
        url,
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer ${token.accessToken}',
        },
      ).timeout(AppConfig.apiTimeout);

      // Expired/invalid access token — refresh once, then retry.
      if (response.statusCode == 401 && !isRetry) {
        _log.i('fetchCurrentUser: 401 — attempting token refresh');
        final refreshed = await refreshAccessToken();
        if (refreshed != null) return fetchCurrentUser(isRetry: true);
        return null; // refresh failed (session ended or transient)
      }

      if (response.statusCode != 200) {
        _log.w('fetchCurrentUser: HTTP ${response.statusCode}');
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      // Support both a bare user object and an {status, data} envelope.
      final Map<String, dynamic> userJson =
          (decoded.containsKey('data') && decoded['data'] is Map<String, dynamic>)
              ? decoded['data'] as Map<String, dynamic>
              : decoded;

      final fetched = AuthUser.fromJson(userJson);

      // Merge over the stored (login-provided) user so a null/empty tenant slug
      // from `/me/` doesn't wipe the slug the login token supplied — losing it
      // breaks tenant-routed calls (e.g. the kiosk fetch) after a restart.
      final existing = await readUser();
      final user =
          existing != null ? existing.mergePreservingTenant(fetched) : fetched;

      // Persist so validateSession()/readUser() return the enriched user.
      await _storage.write(
        AppConfig.userStorageKey,
        jsonEncode(user.toJson()),
      );
      _log.i('fetchCurrentUser: ${user.email} '
          'groups=${user.customerGroupIds} slug=${user.tenantSlug} '
          '(fetched slug=${fetched.tenantSlug})');
      return user;
    } on TimeoutException {
      _log.w('fetchCurrentUser: timeout');
      return null;
    } on http.ClientException catch (e) {
      _log.w('fetchCurrentUser: network error ${e.message}');
      return null;
    } catch (e, st) {
      _log.e('fetchCurrentUser: unexpected error', error: e, stackTrace: st);
      return null;
    }
  }

  Future<AuthUser?> validateSession() async {
    final token = await readToken();
    if (token == null || token.isEmpty) return null;
    return readUser();
  }

  Future<void> logout() => clearSession();
}
