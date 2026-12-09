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
