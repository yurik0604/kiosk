import '../../catalog/domain/variant_fields.dart';
import '../../erp/domain/sale_settings.dart';
import 'kiosk_catalog_config.dart';
import 'kiosk_group_ref.dart';
import 'kiosk_home_slides.dart';
import 'kiosk_location.dart';
import 'kiosk_payment_config.dart';
import 'kiosk_preferences.dart';
import 'kiosk_printer_config.dart';
import 'kiosk_rfid_config.dart';
import 'kiosk_scan_mode.dart';

/// A kiosk device — the entity this app instance represents on the backend.
///
/// Mirrors the read/detail shape returned by the `Kiosks` swagger endpoint
/// (`GET /v1/kiosks/` and `GET /v1/kiosks/{id}/`). Example response:
///
/// ```json
/// {
///   "id": 3,
///   "name": "kiosk5",
///   "slug": "kiosk5",
///   "description": "Front-entrance self-checkout kiosk",
///   "location": {"id": 5, "name": "Downtown Store", "label": "DT-01"},
///   "group": {"id": 7, "name": "Retail West", "slug": "retail-west"},
///   "access_code": "5555",
///   "scan_mode": "rfid",
///   "catalog_config": {},
///   "effective_bags": {
///     "enabled": true,
///     "items": [{"source": "catalog", "barcode": "7290012345678"}],
///     "source": "group"
///   },
///   "effective_home_slides": {
///     "enabled": true,
///     "items": [{"image_url": "https://images.guyde.org/acme/main/home/a.jpg"}],
///     "source": "group"
///   },
///   "rfid_config": {
///     "vendor": "Sensormatic IDX-4000",
///     "ip": "192.168.1.50",
///     "port": 5084,
///     "prevent_duplicates": true,
///     "antennas": [1, 2, 3, 4],
///     "power": [18, 18, 18, 18],
///     "mask": ""
///   },
///   "effective_payment_config": {
///     "enabled": true, "vendor": "simulator", "config": {}, "missing": [],
///     "gift_cards": ["dreamcard", "buyme"]
///   },
///   "sale_settings": {
///     "erp": true, "invoice_sms": false, "tenders": ["credit_card"],
///     "item_code_map": {}
///   },
///   "variant_fields": {
///     "color": {"name": "color_desc", "code": "color_code"},
///     "size": {"name": "size", "code": null}
///   },
///   "preferences": {"default_language": "he"},
///   "created_at": "2026-07-26T12:34:56Z"
/// }
/// ```
class Kiosk {
  const Kiosk({
    required this.id,
    required this.name,
    required this.slug,
    required this.description,
    this.location,
    this.group,
    required this.accessCode,
    this.scanMode = KioskScanMode.fallback,
    this.catalogConfig = const KioskCatalogConfig(),
    this.bags = KioskBagsConfig.none,
    this.homeSlides = KioskHomeSlides.none,
    required this.rfidConfig,
    this.printerConfig = const KioskPrinterConfig(),
    this.paymentConfig = const KioskPaymentConfig(),
    this.preferences = const KioskPreferences(),
    this.saleSettings = SaleSettings.none,
    this.variantFields = VariantFields.none,
    this.lastReceiptSeq = 0,
    this.createdAt,
  });

  /// Kiosk's unique id (backend primary key).
  final int id;

  /// Human-friendly kiosk name (auto-generated as `kiosk<location_id>` when
  /// blank on the backend).
  final String name;

  /// URL-safe unique identifier (unique per tenant).
  final String slug;

  final String description;

  /// Nested location the kiosk is installed at. Null if the backend omits it.
  final KioskLocation? location;

  /// Nested customer group the kiosk belongs to. Null if unassigned.
  final KioskGroupRef? group;

  /// Access code used to unlock the kiosk app (4 to 6 digits).
  final String accessCode;

  /// How shoppers put items into the cart (`scan_mode`): RFID (the reader
  /// runs) or barcode only (the reader is never connected).
  /// [KioskScanMode.fallback] when the backend sent none (an older one).
  final KioskScanMode scanMode;

  /// Catalog settings (`catalog_config`), e.g. the shopping bags offered.
  final KioskCatalogConfig catalogConfig;

  /// The shopping bags this kiosk offers (`effective_bags`): its group's
  /// (`pos_settings.bags`), or the kiosk's own when its `catalog_config.bags`
  /// overrides them. A backend that predates group bags sends no
  /// `effective_bags`; the kiosk's own `catalog_config.bags` applies then.
  final KioskBagsConfig bags;

  /// The photos the home screen fades through (`effective_home_slides`): its
  /// group's, or the kiosk's own. [KioskHomeSlides.none] from a backend that
  /// predates the setting.
  final KioskHomeSlides homeSlides;

  /// RFID reader configuration for this kiosk.
  final KioskRfidConfig rfidConfig;

  /// Receipt-printer configuration for this kiosk (`printer_config`). Defaults
  /// to an unconfigured printer, in which case the app falls back to simulated
  /// receipt delivery.
  final KioskPrinterConfig printerConfig;

  /// The payment software this kiosk uses (`effective_payment_config`): which
  /// terminal adapter drives its EMV terminal, and that vendor's settings.
  final KioskPaymentConfig paymentConfig;

  /// Device-level preferences (`preferences`), e.g. the default UI language.
  /// Defaults to app defaults when the backend omits the blob.
  final KioskPreferences preferences;

  /// The group's sales settings as published by the backend (`sale_settings`,
  /// read-only, no credentials). The backend tells the ERP about the sales.
  final SaleSettings saleSettings;

  /// Which catalog `attrs` keys hold an item's colour and size, as shown
  /// (`variant_fields`, from the group catalog's config; read-only). None from
  /// an older backend or a catalog without it: no colour / size is shown.
  final VariantFields variantFields;

  /// The highest receipt count the backend holds for this kiosk
  /// (`last_receipt_seq`, read-only; 0 when none). The kiosk's receipt counter
  /// never issues a number at or below it, so a wiped or replaced device
  /// continues its series instead of starting again at 1.
  final int lastReceiptSeq;

  /// Server-side creation timestamp (read-only).
  final DateTime? createdAt;

  int? get groupId => group?.id;
  int? get locationId => location?.id;

  factory Kiosk.fromJson(Map<String, dynamic> json) {
    final location = json['location'];
    final group = json['group'];
    final catalogConfig = KioskCatalogConfig.fromJson(
      json['catalog_config'] as Map<String, dynamic>? ?? const {},
    );
    final effectiveBags = json['effective_bags'];
    final effectiveHomeSlides = json['effective_home_slides'];
    return Kiosk(
      id: json['id'] as int,
      name: json['name'] as String? ?? '',
      slug: json['slug'] as String? ?? '',
      description: json['description'] as String? ?? '',
      location: location is Map<String, dynamic>
          ? KioskLocation.fromJson(location)
          : null,
      group: group is Map<String, dynamic>
          ? KioskGroupRef.fromJson(group)
          : null,
      accessCode: json['access_code'] as String? ?? '',
      scanMode: KioskScanMode.parse(json['scan_mode']),
      catalogConfig: catalogConfig,
      bags: effectiveBags is Map
          ? KioskBagsConfig.fromJson(effectiveBags)
          : catalogConfig.bags,
      homeSlides: effectiveHomeSlides is Map
          ? KioskHomeSlides.fromJson(effectiveHomeSlides)
          : KioskHomeSlides.none,
      rfidConfig: KioskRfidConfig.fromJson(
        json['rfid_config'] as Map<String, dynamic>? ?? const {},
      ),
      printerConfig: KioskPrinterConfig.fromJson(
        json['printer_config'] as Map<String, dynamic>? ?? const {},
      ),
      paymentConfig: KioskPaymentConfig.fromJson(
        json['effective_payment_config'] as Map<String, dynamic>? ?? const {},
      ),
      preferences: KioskPreferences.fromJson(
        json['preferences'] as Map<String, dynamic>? ?? const {},
      ),
      saleSettings: SaleSettings.fromJson(
        json['sale_settings'] as Map<String, dynamic>? ?? const {},
      ),
      variantFields: VariantFields.fromJson(json['variant_fields']),
      lastReceiptSeq: (json['last_receipt_seq'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'slug': slug,
      'description': description,
      'location': location?.toJson(),
      'group': group?.toJson(),
      'access_code': accessCode,
      'scan_mode': scanMode.wireId,
      'catalog_config': catalogConfig.toJson(),
      'effective_bags': bags.toJson(),
      'effective_home_slides': homeSlides.toJson(),
      'rfid_config': rfidConfig.toJson(),
      'printer_config': printerConfig.toJson(),
      'effective_payment_config': paymentConfig.toJson(),
      'preferences': preferences.toJson(),
      'sale_settings': saleSettings.toJson(),
      'variant_fields': variantFields.toJson(),
      'last_receipt_seq': lastReceiptSeq,
      'created_at': createdAt?.toIso8601String(),
    };
  }

  Kiosk copyWith({
    int? id,
    String? name,
    String? slug,
    String? description,
    KioskLocation? location,
    KioskGroupRef? group,
    String? accessCode,
    KioskScanMode? scanMode,
    KioskCatalogConfig? catalogConfig,
    KioskBagsConfig? bags,
    KioskHomeSlides? homeSlides,
    KioskRfidConfig? rfidConfig,
    KioskPrinterConfig? printerConfig,
    KioskPaymentConfig? paymentConfig,
    KioskPreferences? preferences,
    SaleSettings? saleSettings,
    VariantFields? variantFields,
    int? lastReceiptSeq,
    DateTime? createdAt,
  }) {
    return Kiosk(
      id: id ?? this.id,
      name: name ?? this.name,
      slug: slug ?? this.slug,
      description: description ?? this.description,
      location: location ?? this.location,
      group: group ?? this.group,
      accessCode: accessCode ?? this.accessCode,
      scanMode: scanMode ?? this.scanMode,
      catalogConfig: catalogConfig ?? this.catalogConfig,
      bags: bags ?? this.bags,
      homeSlides: homeSlides ?? this.homeSlides,
      rfidConfig: rfidConfig ?? this.rfidConfig,
      printerConfig: printerConfig ?? this.printerConfig,
      paymentConfig: paymentConfig ?? this.paymentConfig,
      preferences: preferences ?? this.preferences,
      saleSettings: saleSettings ?? this.saleSettings,
      variantFields: variantFields ?? this.variantFields,
      lastReceiptSeq: lastReceiptSeq ?? this.lastReceiptSeq,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  String toString() =>
      'Kiosk{id: $id, name: $name, slug: $slug, '
      'group: ${group?.id}, location: ${location?.id}}';

  /// [lastReceiptSeq] is left out: it moves with every sale and is not
  /// configuration.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Kiosk &&
        other.id == id &&
        other.name == name &&
        other.slug == slug &&
        other.description == description &&
        other.location == location &&
        other.group == group &&
        other.accessCode == accessCode &&
        other.scanMode == scanMode &&
        other.catalogConfig == catalogConfig &&
        other.bags == bags &&
        other.homeSlides == homeSlides &&
        other.rfidConfig == rfidConfig &&
        other.printerConfig == printerConfig &&
        other.paymentConfig == paymentConfig &&
        other.preferences == preferences &&
        other.saleSettings == saleSettings &&
        other.variantFields == variantFields &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    slug,
    description,
    location,
    group,
    accessCode,
    scanMode,
    catalogConfig,
    bags,
    homeSlides,
    rfidConfig,
    printerConfig,
    paymentConfig,
    preferences,
    saleSettings,
    variantFields,
    createdAt,
  );
}
