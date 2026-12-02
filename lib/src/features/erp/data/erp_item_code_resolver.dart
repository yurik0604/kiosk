import '../domain/sale_settings.dart';

/// The local-catalog view of one sellable item that ERP codes are resolved
/// from. Built from a live `CatalogItem` (pre-flight) or from a persisted
/// `TxnLineItem` snapshot (payload build), so both paths resolve identically.
class ErpItemSource {
  const ErpItemSource({
    required this.barcode,
    required this.model,
    required this.name,
    required this.attrs,
  });

  final String barcode;
  final String model;
  final String name;
  final Map<String, String> attrs;
}

/// ERP codes resolved for one item.
class ErpItemCodes {
  const ErpItemCodes({
    required this.itemCode,
    required this.colorCode,
    required this.colorDesc,
    required this.sizeCode,
    required this.sizeDesc,
  });

  final String itemCode;
  final String colorCode;
  final String colorDesc;
  final String sizeCode;
  final String sizeDesc;
}

/// Why an item's codes could not be resolved.
enum ErpItemIssueReason {
  missingItemCode,
  itemCodeTooLong,
  missingColor,
  colorCodeTooLong,
  missingSize,
  sizeCodeTooLong,
}

class ErpItemIssue {
  const ErpItemIssue({
    required this.barcode,
    required this.name,
    required this.reason,
    this.value,
  });

  final String barcode;
  final String name;
  final ErpItemIssueReason reason;

  /// The offending value, when there is one (e.g. an over-long code).
  final String? value;

  @override
  String toString() =>
      '$barcode ($name): ${reason.name}${value == null ? '' : ' "$value"'}';
}

/// Result of resolving one item: exactly one of [codes] / [issue] is set.
class ErpItemResolution {
  const ErpItemResolution._(this.codes, this.issue);
  const ErpItemResolution.ok(ErpItemCodes codes) : this._(codes, null);
  const ErpItemResolution.failed(ErpItemIssue issue) : this._(null, issue);

  final ErpItemCodes? codes;
  final ErpItemIssue? issue;

  bool get isOk => codes != null;
}

/// Resolves ERP item / color / size codes from the local catalog using the
/// kiosk's [ErpFieldMap]. Pure and synchronous — no network: the local catalog
/// (synced from the backend on change) is the single source of codes.
///
/// Rules:
/// - **item code** ← the mapped field, verbatim.
/// - **color** ← the mapped code attribute; when absent, the leading code token
///   of the description (`"002 שחור"` → code `002`, desc `שחור`); a description
///   that is itself a code (`"002"`) is used as both. A plain name with no code
///   (`"Black"`) falls back to [ErpFieldMap.defaultColorCode].
/// - **size** ← the mapped code attribute, else the size value itself (sizes are
///   their own codes: `M`, `42`, `6-12M`), else [ErpFieldMap.defaultSizeCode].
/// - Codes are never truncated (a cut code would be a different item); an
///   over-long code is an issue. Descriptions are truncated to the ERP limit.
class ErpItemCodeResolver {
  const ErpItemCodeResolver(
    this.fieldMap, {
    this.itemCodeMax = 15,
    this.colorCodeMax = 5,
    this.sizeCodeMax = 5,
    this.descMax = 15,
  });

  final ErpFieldMap fieldMap;
  final int itemCodeMax;
  final int colorCodeMax;
  final int sizeCodeMax;
  final int descMax;

  /// A leading code token followed by a name: `002 שחור`, `A-12 Navy`.
  static final RegExp _codePrefixed = RegExp(r'^([0-9A-Za-z./-]+)\s+(\S.*)$');

  /// A value that is only a code: digits/latin letters/separators with at least
  /// one digit (`002`, `0`, `A12`) — a word like `Black` is a name, not a code.
  static final RegExp _codeOnly = RegExp(r'^(?=.*\d)[0-9A-Za-z./-]+$');

  ErpItemResolution resolve(ErpItemSource item) {
    ErpItemResolution fail(ErpItemIssueReason reason, [String? value]) =>
        ErpItemResolution.failed(
          ErpItemIssue(
            barcode: item.barcode,
            name: item.name,
            reason: reason,
            value: value,
          ),
        );

    // --- Item -----------------------------------------------------------
    final itemCode = _field(item, fieldMap.itemCode);
    if (itemCode.isEmpty) return fail(ErpItemIssueReason.missingItemCode);
    if (itemCode.length > itemCodeMax) {
      return fail(ErpItemIssueReason.itemCodeTooLong, itemCode);
    }

    // --- Color ----------------------------------------------------------
    final colorCodeRaw = _field(item, fieldMap.colorCode);
    final colorDescRaw = _field(item, fieldMap.colorDesc);
    String? colorCode;
    String colorDesc = colorDescRaw;
    if (colorCodeRaw.isNotEmpty) {
      colorCode = colorCodeRaw;
      final prefixed = _codePrefixed.firstMatch(colorDescRaw);
      if (prefixed != null && prefixed.group(1) == colorCodeRaw) {
        colorDesc = prefixed.group(2)!;
      }
    } else if (colorDescRaw.isNotEmpty) {
      final prefixed = _codePrefixed.firstMatch(colorDescRaw);
      if (prefixed != null) {
        colorCode = prefixed.group(1);
        colorDesc = prefixed.group(2)!;
      } else if (_codeOnly.hasMatch(colorDescRaw)) {
        colorCode = colorDescRaw;
      } else {
        colorCode = fieldMap.defaultColorCode;
      }
    } else {
      colorCode = fieldMap.defaultColorCode;
    }
    if (colorCode == null || colorCode.isEmpty) {
      return fail(
        ErpItemIssueReason.missingColor,
        colorDescRaw.isEmpty ? null : colorDescRaw,
      );
    }
    if (colorCode.length > colorCodeMax) {
      return fail(ErpItemIssueReason.colorCodeTooLong, colorCode);
    }
    if (colorDesc.isEmpty) colorDesc = colorCode;

    // --- Size -----------------------------------------------------------
    final sizeCodeRaw = _field(item, fieldMap.sizeCode);
    final sizeDescRaw = _field(item, fieldMap.sizeDesc);
    final sizeCode = sizeCodeRaw.isNotEmpty
        ? sizeCodeRaw
        : (sizeDescRaw.isNotEmpty ? sizeDescRaw : fieldMap.defaultSizeCode);
    if (sizeCode == null || sizeCode.isEmpty) {
      return fail(ErpItemIssueReason.missingSize);
    }
    if (sizeCode.length > sizeCodeMax) {
      return fail(ErpItemIssueReason.sizeCodeTooLong, sizeCode);
    }
    final sizeDesc = sizeDescRaw.isNotEmpty ? sizeDescRaw : sizeCode;

    return ErpItemResolution.ok(
      ErpItemCodes(
        itemCode: itemCode,
        colorCode: colorCode,
        colorDesc: _truncate(colorDesc, descMax),
        sizeCode: sizeCode,
        sizeDesc: _truncate(sizeDesc, descMax),
      ),
    );
  }

  static String _field(ErpItemSource item, String key) {
    final String raw;
    switch (key) {
      case 'model':
        raw = item.model;
      case 'barcode':
        raw = item.barcode;
      case 'name':
        raw = item.name;
      default:
        raw = item.attrs[key] ?? '';
    }
    return raw.trim();
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}
