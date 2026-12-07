import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/variant_fields_provider.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/catalog/domain/variant_fields.dart';
import 'package:kiosk/src/core/widgets/info_table.dart';
import 'package:kiosk/src/features/catalog/presentation/catalog_item_details_sheet.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

void main() {
  group('humanizeAttributeKey', () {
    test('splits camelCase and snake_case into a sentence', () {
      expect(humanizeAttributeKey('fabricWeight'), 'Fabric weight');
      expect(humanizeAttributeKey('fabric_weight'), 'Fabric weight');
      expect(humanizeAttributeKey('heel-height'), 'Heel height');
      expect(humanizeAttributeKey('sku'), 'Sku');
    });
  });

  group('colorFromHex', () {
    test('parses with or without #, rejects anything else', () {
      expect(colorFromHex('#FF0000'), const Color(0xFFFF0000));
      expect(colorFromHex('00ff00'), const Color(0xFF00FF00));
      expect(colorFromHex(''), isNull);
      expect(colorFromHex('red'), isNull);
      expect(colorFromHex('#GGGGGG'), isNull);
    });
  });

  testWidgets('shows every identifier, attribute and catalog field', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final item = CatalogItem.create(
      catalogId: 42,
      barcode: '8445035855133',
      barcode1: '7290000000011',
      barcode2: '',
      barcode3: '7290000000035',
      name: 'Old Skool',
      model: 'VN-001',
      modelName: 'Skate',
      description: 'Classic low-top.',
      price: 282,
      imgUrl: '',
      lastUpdateDate: DateTime(2026, 11, 1, 10, 30),
      attrs: {
        'brand': 'Vans',
        'gender': 'women',
        'color': 'red',
        'colorHex': '#FF0000',
        'size': 'L',
        'fabricWeight': '320g',
        'empty': ' ',
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CatalogItemDetailsSheet(item: item)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Header.
    expect(find.text('Old Skool'), findsOneWidget);
    expect(find.text('SKATE'), findsOneWidget);
    // Identifiers: the main barcode, the non-empty extra ones (numbered by
    // position among the shown ones), the model code and name.
    expect(find.text('8445035855133'), findsOneWidget);
    expect(find.text('Barcode 2'), findsOneWidget);
    expect(find.text('7290000000011'), findsOneWidget);
    expect(find.text('Barcode 3'), findsOneWidget);
    expect(find.text('7290000000035'), findsOneWidget);
    expect(find.text('Barcode 4'), findsNothing);
    expect(find.text('VN-001'), findsOneWidget);
    expect(find.text('Classic low-top.'), findsOneWidget);
    // Attributes: known keys translated, gender value localized, unknown keys
    // humanized; colorHex is the swatch (no row) and blank values are skipped.
    expect(find.text('Brand'), findsOneWidget);
    expect(find.text('Vans'), findsOneWidget);
    expect(find.text('Women'), findsOneWidget);
    expect(find.text('Fabric weight'), findsOneWidget);
    expect(find.text('320g'), findsOneWidget);
    expect(find.text('Color hex'), findsNothing);
    expect(find.text('Empty'), findsNothing);
    // No variant_fields: no resolved size / colour rows; the literal `size`
    // and `color` attributes are ordinary rows (humanized key, no swatch).
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('L'), findsOneWidget);
    expect(find.text('Color'), findsOneWidget);
    expect(find.text('red'), findsOneWidget);
    final swatches = tester
        .widgetList<InfoTable>(find.byType(InfoTable))
        .expand((table) => table.rows)
        .where((row) => row.swatch != null);
    expect(swatches, isEmpty);
    // Catalog bookkeeping.
    expect(find.text('Catalog ID'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('Last updated'), findsOneWidget);
  });

  testWidgets('the size and colour rows follow the configured keys', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final item = CatalogItem.create(
      barcode: '1',
      barcode1: '',
      barcode2: '',
      barcode3: '',
      name: 'Item',
      description: '',
      price: 1,
      imgUrl: '',
      lastUpdateDate: DateTime(2026),
      attrs: const {
        'קוד צבע': 'D3',
        'תאור צבע': '002 חלב',
        'מידה': '12',
        'בד': 'כותנה',
        'color': 'white',
        'size': 'XL',
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          variantFieldsProvider.overrideWithValue(
            const VariantFields(
              color: VariantField(name: 'תאור צבע', code: 'קוד צבע'),
              size: VariantField(name: 'מידה'),
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CatalogItemDetailsSheet(item: item)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The resolved values under the translated labels.
    expect(find.text('Color'), findsOneWidget);
    expect(find.text('חלב'), findsOneWidget);
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    // The configured keys get no raw rows of their own.
    expect(find.text('D3'), findsNothing);
    expect(find.text('002 חלב'), findsNothing);
    expect(find.text('קוד צבע'), findsNothing);
    expect(find.text('תאור צבע'), findsNothing);
    expect(find.text('מידה'), findsNothing);
    // A literal color / size key is left out while its role is configured.
    expect(find.text('white'), findsNothing);
    expect(find.text('XL'), findsNothing);
    // Any other attribute is still listed.
    expect(find.text('בד'), findsOneWidget);
    expect(find.text('כותנה'), findsOneWidget);
  });

  testWidgets('opens as a bottom sheet and closes from the footer button', (
    tester,
  ) async {
    final item = CatalogItem.create(
      barcode: '1',
      barcode1: '',
      barcode2: '',
      barcode3: '',
      name: 'Item',
      description: '',
      price: 1,
      imgUrl: '',
      lastUpdateDate: DateTime(2026),
      attrs: const {},
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showCatalogItemDetails(context: context, item: item),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    double sheetTop() => tester.getTopLeft(find.byType(BottomSheet)).dy;
    final screenBottom =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;

    // The sheet starts moving on the very first frame, together with the
    // dimmed background — no wait before it shows.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midSlideTop = sheetTop();
    await tester.pumpAndSettle();
    final restingTop = sheetTop();

    // Mid-slide it is between the bottom edge and its resting place.
    expect(midSlideTop, lessThan(screenBottom));
    expect(midSlideTop, greaterThan(restingTop));

    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogItemDetailsSheet), findsNothing);
  });
}
