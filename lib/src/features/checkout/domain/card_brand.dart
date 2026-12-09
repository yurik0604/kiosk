/// The card brands whose logos the credit-card tile shows: the ones the
/// kiosk's terminal accepts in Israel.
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
  );

  const CardBrand({required this.brandName, required this.logoAsset});

  /// The brand's name, never translated (the logo's semantics label).
  final String brandName;

  /// The brand's logo (SVG or PNG) under `assets/images/payment/`.
  final String logoAsset;
}
