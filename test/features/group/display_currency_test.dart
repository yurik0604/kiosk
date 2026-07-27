import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/group/domain/display_currency.dart';

void main() {
  group('DisplayCurrency.fromJson', () {
    test('parses the display_currency example', () {
      final c = DisplayCurrency.fromJson(const {
        'code': 'ILS',
        'symbol': '₪',
        'name': 'Shekel',
        'position': 'prefix',
      });
      expect(c.code, 'ILS');
      expect(c.symbol, '₪');
      expect(c.name, 'Shekel');
      expect(c.position, CurrencyPosition.prefix);
    });

    test('defaults to ILS/₪/prefix on an empty object', () {
      final c = DisplayCurrency.fromJson(const {});
      expect(c.code, 'ILS');
      expect(c.symbol, '₪');
      expect(c.position, CurrencyPosition.prefix);
    });

    test('unknown position falls back to prefix', () {
      final c = DisplayCurrency.fromJson(const {'position': 'sideways'});
      expect(c.position, CurrencyPosition.prefix);
    });

    test('parses suffix position', () {
      final c = DisplayCurrency.fromJson(const {'position': 'suffix'});
      expect(c.position, CurrencyPosition.suffix);
    });
  });

  group('DisplayCurrency.format', () {
    const ils = DisplayCurrency(
      code: 'ILS',
      symbol: '₪',
      position: CurrencyPosition.prefix,
    );

    test('single-char symbol prefix hugs the number', () {
      const usd = DisplayCurrency(
        code: 'USD',
        symbol: r'$',
        position: CurrencyPosition.prefix,
      );
      expect(usd.format(55), r'$55.00');
      expect(usd.format(-55), r'-$55.00'); // minus outermost-left
    });

    test('multi-char symbol suffix gets a separating space', () {
      const sek = DisplayCurrency(
        code: 'SEK',
        symbol: 'kr',
        position: CurrencyPosition.suffix,
      );
      expect(sek.format(55), '55.00 kr');
    });

    test('symbolOverride (code) is used when the symbol is unprintable', () {
      // Overriding with the code: multi-char → space-separated, position kept.
      expect(ils.format(55, symbolOverride: 'ILS'), 'ILS 55.00');
    });

    test('suffix position with code override places code after the amount', () {
      const suffixIls = DisplayCurrency(
        code: 'ILS',
        symbol: '₪',
        position: CurrencyPosition.suffix,
      );
      expect(suffixIls.format(55, symbolOverride: 'ILS'), '55.00 ILS');
    });
  });
}
