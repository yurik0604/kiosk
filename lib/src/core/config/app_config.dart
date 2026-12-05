import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  AppConfig._();

  /// Build flavor: `local` or `prod`. Selected via `--dart-define=ENV=...`.
  static const String env = String.fromEnvironment(
    'ENV',
    defaultValue: 'local',
  );

  static String get envFile => '.env.$env';

  /// Whether a kiosk configured with the `simulator` payment terminal may use
  /// it. The simulator approves charges without moving money, so a `prod`
  /// build refuses it (card payment is then unavailable) unless explicitly
  /// allowed with `--dart-define=ALLOW_SIMULATED_PAYMENTS=true` (demos).
  static const bool allowSimulatedPayments = bool.fromEnvironment(
    'ALLOW_SIMULATED_PAYMENTS',
    defaultValue: env != 'prod',
  );

  static String get baseUrl =>
      dotenv.maybeGet('BASE_URL') ?? 'http://localhost:8000';

  static const String loginEndpoint = 'auth/token/';

  /// SimpleJWT token-refresh endpoint. Exchanges a valid `refresh` token for a
  /// new `access` (and, with rotation, a new `refresh`). Tenant-agnostic.
  static const String refreshEndpoint = 'auth/token/refresh/';

  /// Current-user endpoint. Tenant-agnostic (no slug in path). Returns the full
  /// user, including `customer_group_ids` and `tenant_slug`, which the login
  /// token response does not carry.
  static const String currentUserEndpoint = 'v1/users/me/';

  /// Group list endpoint (DRF paginated). The tenant slug is injected into the
  /// path by [AuthedApiClient].
  static const String groupsEndpoint = 'v1/groups/';

  /// Current-user kiosk endpoint (`GET v1/kiosks/me/`). Returns the single
  /// kiosk dedicated to the authenticated user (200), or 404 when the user has
  /// no kiosk. The tenant slug is injected into the path by [AuthedApiClient].
  static const String kioskMeEndpoint = 'v1/kiosks/me/';

  /// The kiosk reports its sales here (`POST`, idempotent on the sale uuid).
  /// The tenant slug is injected into the path by [AuthedApiClient].
  static const String kioskSalesEndpoint = 'v1/kiosks/me/sales/';

  /// Status of one reported sale (the ERP invoice number, once known).
  static String kioskSaleStatusEndpoint(String uuid) =>
      'v1/kiosks/me/sales/$uuid/';

  /// The sales list (`GET`): a kiosk's login sees only its own kiosk's sales.
  static const String salesEndpoint = 'v1/sales/';

  /// One sale with its items and payments.
  static String saleEndpoint(int id) => 'v1/sales/$id/';

  /// Catalog endpoints are built per-group:
  ///   GET v1/groups/{id}/catalog/            → catalog metadata
  ///   GET v1/groups/{id}/catalog/download-url/ → presigned download info
  static String catalogEndpoint(int groupId) => 'v1/groups/$groupId/catalog/';
  static String catalogDownloadUrlEndpoint(int groupId) =>
      'v1/groups/$groupId/catalog/download-url/';

  /// Registers this device's FCM token for the logged-in user
  /// (`POST`, idempotent on the token). Tenant-agnostic: the device table is
  /// global and the tenant comes from the JWT.
  static const String registerFcmEndpoint = 'v1/devices/register-fcm/';

  /// The `client_type` this app registers its FCM token as.
  static const String fcmClientType = 'kiosk';

  /// Firebase options for server push, from the environment file
  /// (`FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`,
  /// `FIREBASE_PROJECT_ID` — the kiosk's Android app in the environment's
  /// Firebase project). Null when any is missing: push is then off and the
  /// kiosk relies on its startup / resume catalog checks.
  static FirebaseOptions? get firebaseOptions {
    String? value(String key) {
      final v = dotenv.maybeGet(key)?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    final apiKey = value('FIREBASE_API_KEY');
    final appId = value('FIREBASE_APP_ID');
    final senderId = value('FIREBASE_MESSAGING_SENDER_ID');
    final projectId = value('FIREBASE_PROJECT_ID');
    if (apiKey == null ||
        appId == null ||
        senderId == null ||
        projectId == null) {
      return null;
    }
    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: senderId,
      projectId: projectId,
    );
  }

  static const String tokenStorageKey = 'kiosk_token_data';
  static const String userStorageKey = 'kiosk_user_data';

  /// Group data persisted across restarts.
  static const String groupStorageKey = 'kiosk_group_data';

  /// Kiosk data persisted across restarts (available offline / instantly on the
  /// next boot).
  static const String kioskStorageKey = 'kiosk_kiosk_data';

  /// The Appearance primary color (an `AccentColor` name), kept on this
  /// device across restarts.
  static const String appearanceAccentStorageKey = 'kiosk_appearance_accent';

  static Duration get apiTimeout => Duration(
    seconds: int.tryParse(dotenv.maybeGet('API_TIMEOUT_SECONDS') ?? '') ?? 15,
  );

  static String apiUrl(String path) {
    final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    final tail = path.startsWith('/') ? path.substring(1) : path;
    return '$base$tail';
  }
}
