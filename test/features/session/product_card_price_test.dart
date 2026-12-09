import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/variant_fields_provider.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/catalog/domain/variant_fields.dart';
import 'package:kiosk/src/features/session/data/session_controller.dart';
import 'package:kiosk/src/features/session/domain/cart_item.dart';
import 'package:kiosk/src/features/session/presentation/product_card.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

final _item = CartItem(
  lineId: '1',
  item: CatalogItem.create(
    barcode: '8447034998965',
    barcode1: '',
    barcode2: '',
    barcode3: '',
    name: 'Slippers',
    description: 'Slippers',
    price: 345,
    imgUrl: '',
    lastUpdateDate: DateTime(2026),
    attrs: const {},
  ),
);

class _MemberSession extends SessionController {
  @override
  SessionState build() => SessionState(items: [_item], memberDiscountPct: 5);
}

Future<void> _pumpCard(WidgetTester tester, {required Locale locale}) async {
  tester.view.physicalSize = const Size(1200, 600);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_MemberSession.new),
        variantFieldsProvider.overrideWithValue(VariantFields.none),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Padding(
            // A fractional offset, as mid-scroll.
            padding: const EdgeInsets.only(top: 13.37),
            child: ProductCard(item: _item),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // The list scrolls by fractional pixels and the renderer snaps each text
  // run to the pixel grid on its own: price lines whose baselines aren't whole
  // physical pixels apart round differently mid-scroll and jiggle.
  testWidgets('discount price lines keep whole-pixel baseline distances', (
    tester,
  ) async {
    const dpr = 1.5;
    await _pumpCard(tester, locale: const Locale('en'));

    double baselineOf(String text) {
      final box = tester.renderObject<RenderParagraph>(find.text(text));
      final baseline = box.getDryBaseline(
        box.constraints,
        TextBaseline.alphabetic,
      )!;
      return box.localToGlobal(Offset(0, baseline)).dy;
    }

    // ₪345.00 → −5% (₪17.25) → ₪327.75; the struck original and the discount
    // are decimal-aligned, so they render as whole part + fraction.
    final original = baselineOf('₪345');
    final label = baselineOf('Member discount');
    final discount = baselineOf('-₪17');
    final total = baselineOf('₪327.75');

    expect(label, moreOrLessEquals(discount, epsilon: 1e-6));
    for (final (name, distance) in [
      ('original → discount', discount - original),
      ('discount → final', total - discount),
    ]) {
      final physical = distance * dpr;
      expect(
        physical,
        moreOrLessEquals(physical.roundToDouble(), epsilon: 1e-6),
        reason: '$name is $physical physical px',
      );
    }
  });
}
