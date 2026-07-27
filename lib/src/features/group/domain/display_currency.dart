/// Where the currency symbol sits relative to the amount.
enum CurrencyPosition {
  prefix,
  suffix;

  static CurrencyPosition fromJson(String? value) {
    return value?.toLowerCase() == 'suffix'
        ? CurrencyPosition.suffix
        : CurrencyPosition.prefix;
  }

  String toJson() => name;
}

/// The group's display currency (`group_settings.display_currency`).
///
/// ```json
/// "display_currency": {
///   "code": "ILS",
///   "symbol": "₪",
///   "name": "Shekel",
///   "position": "prefix"
/// }
/// ```
///
/// [position] governs whether [symbol] is placed before or after the amount
/// (`₪55.00` vs `55.00₪`). [format] composes the display string accordingly.
class DisplayCurrency {
  const DisplayCurrency({
    this.code = 'ILS',
    this.symbol = '₪',
    this.name = 'Shekel',
    this.position = CurrencyPosition.prefix,
  });

  /// ISO currency code, e.g. `ILS`, `USD`.
  final String code;

  /// Display symbol, e.g. `₪`, `$`.
  final String symbol;

  /// Human-readable currency name, e.g. `Shekel`.
  final String name;

  /// Symbol placement relative to the amount.
  final CurrencyPosition position;

  static const DisplayCurrency ils = DisplayCurrency();

  factory DisplayCurrency.fromJson(Map<String, dynamic> json) {
    return DisplayCurrency(
      code: json['code'] as String? ?? 'ILS',
      symbol: json['symbol'] as String? ?? '₪',
      name: json['name'] as String? ?? '',
      position: CurrencyPosition.fromJson(json['position'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'symbol': symbol,
        'name': name,
        'position': position.toJson(),
      };

  DisplayCurrency copyWith({
    String? code,
    String? symbol,
    String? name,
    CurrencyPosition? position,
  }) {
    return DisplayCurrency(
      code: code ?? this.code,
      symbol: symbol ?? this.symbol,
      name: name ?? this.name,
      position: position ?? this.position,
    );
  }

  /// Formats [value] with the symbol placed per [position], e.g. `₪55.00` or
  /// `55.00₪`. A negative value keeps the minus outermost-left: `-₪55.00`.
  ///
  /// Pass a [symbolOverride] (typically [code]) when the raw [symbol] isn't
  /// renderable in the target medium — e.g. a thermal printer whose code page
  /// can't encode `₪`. Position is still honored: `ILS 55.00` / `55.00 ILS`.
  String format(
    double value, {
    int fractionDigits = 2,
    String? symbolOverride,
  }) {
    final sym = symbolOverride ?? symbol;
    final negative = value < 0;
    final body = value.abs().toStringAsFixed(fractionDigits);
    final sign = negative ? '-' : '';
    // A multi-character token (like a code) reads better with a separating
    // space; a single glyph hugs the number.
    final needsSpace = sym.length > 1;
    switch (position) {
      case CurrencyPosition.prefix:
        return '$sign$sym${needsSpace ? ' ' : ''}$body';
      case CurrencyPosition.suffix:
        return '$sign$body${needsSpace ? ' ' : ''}$sym';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is DisplayCurrency &&
      other.code == code &&
      other.symbol == symbol &&
      other.name == name &&
      other.position == position;

  @override
  int get hashCode => Object.hash(code, symbol, name, position);
}
