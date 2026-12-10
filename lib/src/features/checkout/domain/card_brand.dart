/// The card brands whose logos the credit-card tile can show — the ones card
/// terminals accept in Israel. Which of them a kiosk shows is set in the
/// dashboard (`payment_config.card_brands`, delivered to the kiosk as
/// `effective_payment_config.card_brands`); the terminal itself decides what
/// it really accepts. The wire id is the enum's [name].
enum CardBrand {
  visa(brandName: 'Visa', logoAsset: 'assets/images/payment/visa.svg'),
  mastercard(
    brandName: 'Mastercard',
    logoAsset: 'assets/images/payment/mastercard.svg',
  ),
  amex(
    brandName: 'American Express',
    logoAsset: 'assets/images/payment/amex.svg',
  ),
  isracard(
    brandName: 'Isracard',
    logoAsset: 'assets/images/payment/isracard.png',
  ),
  diners(
    brandName: 'Diners Club',
    logoAsset: 'assets/images/payment/diners.svg',
  );

  const CardBrand({required this.brandName, required this.logoAsset});

  /// The brand's name, never translated (the logo's semantics label).
  final String brandName;

  /// The brand's logo (SVG or PNG) under `assets/images/payment/`.
  final String logoAsset;

  /// The backend's id of the brand.
  String get wireId => name;

  /// The brand of the card a terminal approved: from the terminal's
  /// [brandName] (Israeli terminals report it in Hebrew, e.g. `ויזה`), else
  /// from the issuer prefix (BIN) of the [maskedPan], e.g. `458008XXXXXX3303`.
  /// Null when neither tells.
  static CardBrand? detect({String? brandName, String? maskedPan}) {
    final name = brandName?.toLowerCase() ?? '';
    for (final (brand, words) in _brandWords) {
      if (words.any(name.contains)) return brand;
    }
    final digits = RegExp(r'^\d+').stringMatch(maskedPan?.trim() ?? '') ?? '';
    if (digits.isEmpty) return null;
    if (digits.startsWith('4')) return CardBrand.visa;
    if (digits.startsWith(RegExp('3[47]'))) return CardBrand.amex;
    if (digits.startsWith(RegExp('3(0[0-5]|[68])'))) return CardBrand.diners;
    if (digits.startsWith(RegExp('5[1-5]'))) return CardBrand.mastercard;
    if (digits.length >= 4) {
      final four = int.parse(digits.substring(0, 4));
      if (four >= 2221 && four <= 2720) return CardBrand.mastercard;
    }
    return null;
  }

  /// Words that name each brand, in English and Hebrew (lower case). Diners
  /// and Amex come first: their Hebrew names hold no other brand's word.
  static const _brandWords = [
    (CardBrand.amex, ['amex', 'american', 'אמריקן']),
    (CardBrand.diners, ['diners', 'דיינרס']),
    (CardBrand.isracard, ['isracard', 'ישראכרט']),
    (CardBrand.mastercard, ['master', 'מאסטרקארד', 'מסטרקארד']),
    (CardBrand.visa, ['visa', 'ויזה']),
  ];

  /// The brands whose ids are in [ids], in display order; ids this app
  /// doesn't know (a newer backend) are left out.
  static List<CardBrand> fromWireIds(Iterable<String> ids) {
    final enabled = ids.toSet();
    return [
      for (final brand in values)
        if (enabled.contains(brand.wireId)) brand,
    ];
  }
}
