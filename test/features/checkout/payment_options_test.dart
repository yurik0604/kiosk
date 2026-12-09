import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/checkout/domain/card_brand.dart';
import 'package:kiosk/src/features/checkout/domain/gift_card_program.dart';
import 'package:kiosk/src/features/kiosk/domain/kiosk_payment_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KioskPaymentConfig.giftCards', () {
    test('reads the gift-card programs the dashboard switched on', () {
      final config = KioskPaymentConfig.fromJson({
        'enabled': true,
        'vendor': 'simulator',
        'config': <String, dynamic>{},
        'missing': <String>[],
        'gift_cards': ['buyme', 'dreamcard'],
      });
      expect(config.giftCards, ['buyme', 'dreamcard']);
      expect(config.toJson()['gift_cards'], ['buyme', 'dreamcard']);
      expect(KioskPaymentConfig.fromJson(config.toJson()), config);
    });

    test('a backend that predates gift cards offers none', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'enabled': true, 'vendor': 'simulator'},
        {'enabled': true, 'vendor': 'simulator', 'gift_cards': null},
        {'enabled': true, 'vendor': 'simulator', 'gift_cards': 'buyme'},
      ]) {
        expect(KioskPaymentConfig.fromJson(json).giftCards, isEmpty);
      }
    });

    test('gift cards are part of equality', () {
      expect(
        const KioskPaymentConfig(giftCards: ['buyme']),
        isNot(const KioskPaymentConfig()),
      );
    });
  });

  group('GiftCardProgram.fromWireIds', () {
    test('keeps the display order and drops ids this app does not know', () {
      expect(GiftCardProgram.fromWireIds(['buyme', 'newcard', 'dreamcard']), [
        GiftCardProgram.dreamcard,
        GiftCardProgram.buyme,
      ]);
      expect(GiftCardProgram.fromWireIds(const []), isEmpty);
    });
  });

  group('payment logos', () {
    final assets = [
      for (final brand in CardBrand.values) brand.logoAsset,
      for (final program in GiftCardProgram.values) program.logoAsset,
    ];

    for (final asset in assets) {
      test('$asset is bundled', () async {
        final data = await rootBundle.load(asset);
        expect(data.lengthInBytes, greaterThan(0));
      });
    }
  });
}
