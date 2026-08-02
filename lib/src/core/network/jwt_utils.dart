import 'dart:convert';

/// Minimal, dependency-free JWT helpers. Decodes (does NOT verify) the payload
/// to read standard claims like `exp`. Used only for local expiry checks so a
/// boot on a locally-expired token can route to login without a round-trip.
class JwtUtils {
  JwtUtils._();

  /// Decode a JWT payload without verification. Null when malformed.
  static Map<String, dynamic>? decodePayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    }
  }

  /// Token expiry as a [DateTime], or null when absent/unparseable.
  static DateTime? expiration(String token) {
    final exp = decodePayload(token)?['exp'];
    if (exp == null) return null;
    final seconds = int.tryParse(exp.toString());
    if (seconds == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }

  /// Whether the token is already past its `exp`. A token with no `exp` claim is
  /// treated as NOT expired (we can't prove it is). [leeway] guards against
  /// minor clock skew — a token within [leeway] of expiring counts as expired so
  /// we refresh proactively rather than send a request doomed to 401.
  static bool isExpired(
    String token, {
    Duration leeway = const Duration(seconds: 30),
  }) {
    final exp = expiration(token);
    if (exp == null) return false;
    return DateTime.now().toUtc().add(leeway).isAfter(exp);
  }
}
