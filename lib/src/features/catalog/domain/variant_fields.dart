import 'package:flutter/foundation.dart';

/// A numeric code in front of a name (`002 שחור`): left off the shown text.
final RegExp _codePrefix = RegExp(r'^\d+\s+(?=\D)');

/// A `#rrggbb` colour (either case; normalised to lower case).
final RegExp _hexColor = RegExp(r'^#[0-9a-fA-F]{6}$');

/// [value] trimmed, with a leading numeric code dropped (`002 שחור` → `שחור`)
/// unless that leaves nothing.
String _withoutCode(String value) {
  final trimmed = value.trim();
  final shown = trimmed.replaceFirst(_codePrefix, '');
  return shown.isEmpty ? trimmed : shown;
}

/// A size's leading number before a word (`42 EU`, `42.5 EU`, `42,5 EU`).
final RegExp _sizeNumber = RegExp(r'^(\d+(?:[.,]\d+)?)\s+(?=\D)');

/// [value] trimmed; only its number when a number leads it (`42 EU` → `42`).
String _leadingNumber(String value) {
  final trimmed = value.trim();
  return _sizeNumber.firstMatch(trimmed)?.group(1) ?? trimmed;
}

/// [value] as the swatch table's names are matched: without its leading code,
/// case-insensitive.
String _nameKey(String value) => _withoutCode(value).toLowerCase();

/// One entry of the colour role's code → colour table (`swatches`).
@immutable
class VariantSwatch {
  const VariantSwatch({required this.color, this.name});

  /// The colour, `#rrggbb` in lower case.
  final String color;

  /// The catalog's name for the code (e.g. `002 שחור`); null when unknown.
  final String? name;

  /// Parses an entry leniently: null unless its `color` is a `#rrggbb`.
  static VariantSwatch? fromJson(Object? json) {
    if (json is! Map) return null;
    final color = json['color'];
    if (color is! String || !_hexColor.hasMatch(color.trim())) return null;
    final name = json['name'];
    return VariantSwatch(
      color: color.trim().toLowerCase(),
      name: name is String && name.trim().isNotEmpty ? name.trim() : null,
    );
  }

  Map<String, dynamic> toJson() => {'color': color, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is VariantSwatch && other.color == color && other.name == name;

  @override
  int get hashCode => Object.hash(color, name);

  @override
  String toString() => 'VariantSwatch{color: $color, name: $name}';
}

/// One variant role of a catalog item (its colour or its size): the `attrs`
/// key holding its name and the one holding its code. At least one is set.
/// The colour role may also carry [swatches], its code → colour table.
@immutable
class VariantField {
  const VariantField({this.name, this.code, this.swatches = const {}})
    : assert(name != null || code != null);

  /// `attrs` key of the shown text (e.g. `תאור צבע`).
  final String? name;

  /// `attrs` key of the code (e.g. `קוד צבע`), shown when the name is empty.
  final String? code;

  /// The colour of each code value (`D3` → `#f2ede1`; keyed by the name values
  /// when the role has no [code]), in the backend's order. Empty when none.
  final Map<String, VariantSwatch> swatches;

  /// Per role: the swatch colour of each entry's name and key, without its
  /// leading code and lower-cased; the first entry wins. Built on first use.
  static final Expando<Map<String, String>> _nameIndexes = Expando();

  /// Parses a role leniently: a non-string or blank key is ignored, and a role
  /// left with neither key is none (null). [withSwatches] reads its `swatches`
  /// (the colour role's), skipping an entry without a valid colour.
  static VariantField? fromJson(Object? json, {bool withSwatches = false}) {
    if (json is! Map) return null;
    final name = _key(json['name']);
    final code = _key(json['code']);
    if (name == null && code == null) return null;
    final rawSwatches = withSwatches ? json['swatches'] : null;
    return VariantField(
      name: name,
      code: code,
      swatches: {
        if (rawSwatches is Map)
          for (final MapEntry(:key, :value) in rawSwatches.entries)
            ?_key(key): ?VariantSwatch.fromJson(value),
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'code': code,
    if (swatches.isNotEmpty)
      'swatches': {
        for (final MapEntry(:key, :value) in swatches.entries)
          key: value.toJson(),
      },
  };

  /// The `attrs` keys this role reads.
  List<String> get keys => [?name, ?code];

  /// The colour shown, given the item's attribute lookup [attr] (an absent
  /// key reads as empty): the name's value with a leading numeric code dropped
  /// (`002 שחור` → `שחור`), else the code's value as is, else empty.
  String colorTextOf(String Function(String key) attr) =>
      _textOf(attr, _withoutCode);

  /// The size shown, given the item's attribute lookup [attr] (an absent key
  /// reads as empty): the name's value, only its number when a number leads
  /// it (`42 EU` → `42`, `42,5 EU` → `42,5`; `M`, `6-12M` as they are), else
  /// the code's value as is, else empty.
  String sizeTextOf(String Function(String key) attr) =>
      _textOf(attr, _leadingNumber);

  /// The name's value (trimmed, shown through [shown]), else the code's.
  String _textOf(
    String Function(String key) attr,
    String Function(String value) shown,
  ) {
    final name = this.name;
    final nameValue = name == null ? '' : attr(name).trim();
    if (nameValue.isNotEmpty) return shown(nameValue);
    final code = this.code;
    return code == null ? '' : attr(code).trim();
  }

  /// The [swatches] colour of the item read with [attr]: by its code value,
  /// else by its shown colour ([colorTextOf]) matched, case-insensitively and without
  /// a leading code, against each entry's name and key. Null when none.
  String? swatchOf(String Function(String key) attr) {
    if (swatches.isEmpty) return null;
    final code = this.code;
    if (code != null) {
      final byCode = swatches[attr(code).trim()];
      if (byCode != null) return byCode.color;
    }
    final text = colorTextOf(attr);
    return text.isEmpty ? null : _nameIndex[_nameKey(text)];
  }

  Map<String, String> get _nameIndex =>
      _nameIndexes[this] ??= _buildNameIndex();

  Map<String, String> _buildNameIndex() {
    final index = <String, String>{};
    for (final MapEntry(:key, value: swatch) in swatches.entries) {
      if (swatch.name case final name?) {
        index.putIfAbsent(_nameKey(name), () => swatch.color);
      }
      index.putIfAbsent(_nameKey(key), () => swatch.color);
    }
    return index;
  }

  static String? _key(Object? value) {
    if (value is! String) return null;
    final key = value.trim();
    return key.isEmpty ? null : key;
  }

  @override
  bool operator ==(Object other) =>
      other is VariantField &&
      other.name == name &&
      other.code == code &&
      mapEquals(other.swatches, swatches);

  @override
  int get hashCode => Object.hash(
    name,
    code,
    Object.hashAllUnordered(
      swatches.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() =>
      'VariantField{name: $name, code: $code, swatches: ${swatches.length}}';
}

/// Which `attrs` keys hold a catalog item's colour and size, published by the
/// backend on the kiosk (`variant_fields`, from its group catalog's config):
///
/// ```json
/// "variant_fields": {
///   "color": {
///     "name": "תאור צבע", "code": "קוד צבע",
///     "swatches": {"D3": {"color": "#f2ede1", "name": "חלב"}}
///   },
///   "size": {"name": "מידה", "code": null}
/// }
/// ```
///
/// An item's colour and size come from these keys alone: a role left out (or
/// the whole setting, from an older backend or a catalog without it) shows no
/// colour / size. Only what is shown reads this; the ERP codes have their own
/// map (`sale_settings.item_code_map`).
@immutable
class VariantFields {
  const VariantFields({this.color, this.size});

  /// Nothing configured: no colour or size is shown.
  static const VariantFields none = VariantFields();

  final VariantField? color;
  final VariantField? size;

  bool get isEmpty => color == null && size == null;

  /// Every `attrs` key a configured role reads.
  Set<String> get keys => {...?color?.keys, ...?size?.keys};

  /// Parses `variant_fields` leniently: anything but an object is [none], and
  /// unknown roles are ignored.
  factory VariantFields.fromJson(Object? json) {
    if (json is! Map) return none;
    final color = VariantField.fromJson(json['color'], withSwatches: true);
    final size = VariantField.fromJson(json['size']);
    if (color == null && size == null) return none;
    return VariantFields(color: color, size: size);
  }

  /// As the backend sends it: only the roles set; null when none is.
  Map<String, dynamic>? toJson() => isEmpty
      ? null
      : {
          if (color case final color?) 'color': color.toJson(),
          if (size case final size?) 'size': size.toJson(),
        };

  @override
  bool operator ==(Object other) =>
      other is VariantFields && other.color == color && other.size == size;

  @override
  int get hashCode => Object.hash(color, size);

  @override
  String toString() => 'VariantFields{color: $color, size: $size}';
}
