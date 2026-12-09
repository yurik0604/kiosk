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

  group('KioskPaymentConfig.cardBrands', () {
    test('reads the card brands the dashboard chose, and round-trips', () {
      final config = KioskPaymentConfig.fromJson({
        'enabled': true,
        'vendor': 'simulator',
        'card_brands': ['visa', 'diners'],
      });
      expect(config.cardBrands, ['visa', 'diners']);
      expect(config.toJson()['card_brands'], ['visa', 'diners']);
      expect(KioskPaymentConfig.fromJson(config.toJson()), config);
    });

    test('an empty list means no logos, not every brand', () {
      final config = KioskPaymentConfig.fromJson({'card_brands': <String>[]});
      expect(config.cardBrands, isEmpty);
    });

    test('a backend that predates the setting leaves it unset (all)', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'enabled': true, 'vendor': 'simulator'},
        {'enabled': true, 'vendor': 'simulator', 'card_brands': null},
        {'enabled': true, 'vendor': 'simulator', 'card_brands': 'visa'},
      ]) {
        expect(KioskPaymentConfig.fromJson(json).cardBrands, isNull);
      }
      expect(
        const KioskPaymentConfig().toJson().containsKey('card_brands'),
        isFalse,
      );
    });

    test('card brands are part of equality and survive local overrides', () {
      const config = KioskPaymentConfig(cardBrands: ['amex']);
      expect(config, isNot(const KioskPaymentConfig()));
      expect(config.withLocalOverrides({'api_key': 'k'}).cardBrands, ['amex']);
    });
  });

  group('CardBrand.fromWireIds', () {
    test('keeps the display order and drops ids this app does not know', () {
      expect(CardBrand.fromWireIds(['diners', 'unionpay', 'visa']), [
        CardBrand.visa,
        CardBrand.diners,
      ]);
      expect(CardBrand.fromWireIds(const []), isEmpty);
    });

    test('wire ids are the backend\'s', () {
      expect(CardBrand.values.map((b) => b.wireId), [
        'visa',
        'mastercard',
        'amex',
        'isracard',
        'diners',
      ]);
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
