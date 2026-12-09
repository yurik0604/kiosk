/// A gift-card program a kiosk may offer at checkout, switched on per kiosk in
/// the dashboard (`payment_config.gift_cards`, delivered to the kiosk as
/// `effective_payment_config.gift_cards`).
///
/// Only the tile is shown for now: redemption is not implemented, so tapping it
/// tells the shopper it's coming soon and nothing is charged.
enum GiftCardProgram {
  /// Fox Group's DreamCard gift card (FOX, Mango, American Eagle, Foot Locker…).
  dreamcard(
    wireId: 'dreamcard',
    brandName: 'DreamCard',
    logoAsset: 'assets/images/payment/dreamcard.png',
  ),

  /// BUYME's multi-brand gift card.
  buyme(
    wireId: 'buyme',
    brandName: 'BUYME',
    logoAsset: 'assets/images/payment/buyme.svg',
  ),

  /// Gifta's gift card for Haredi-sector chains.
  gifta(
    wireId: 'gifta',
    brandName: 'Gifta',
    logoAsset: 'assets/images/payment/gifta.svg',
  ),

  /// Nedarim Plus's shopping card, loaded by charities and institutions.
  nedarim(
    wireId: 'nedarim',
    brandName: 'Nedarim Card',
    logoAsset: 'assets/images/payment/nedarim.png',
  ),

  /// כארדכל, the Haredi public's benefits card (its brand is Hebrew only).
  cardkol(
    wireId: 'cardkol',
    brandName: 'כארדכל',
    logoAsset: 'assets/images/payment/cardkol.svg',
  );

  const GiftCardProgram({
    required this.wireId,
    required this.brandName,
    required this.logoAsset,
  });

  /// The backend's id of the program.
  final String wireId;

  /// The program's brand name, never translated.
  final String brandName;

  /// The program's logo (SVG or PNG) under `assets/images/payment/`.
  final String logoAsset;

  /// The programs whose ids are in [ids], in display order; ids this app
  /// doesn't know (a newer backend) are left out.
  static List<GiftCardProgram> fromWireIds(Iterable<String> ids) {
    final enabled = ids.toSet();
    return [
      for (final program in values)
        if (enabled.contains(program.wireId)) program,
    ];
  }
}
