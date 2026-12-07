import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/variant_fields_provider.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/catalog/domain/variant_fields.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader_controller.dart';
import 'package:kiosk/src/features/rfid/domain/reader_status.dart';
import 'package:kiosk/src/features/tag_restore/data/tag_product.dart';
import 'package:kiosk/src/features/tag_restore/data/tag_restore_controller.dart';
import 'package:kiosk/src/features/tag_restore/domain/tag_mark_codec.dart';
import 'package:kiosk/src/features/tag_restore/presentation/tag_restore_screen.dart';
import 'package:kiosk/src/l10n/generated/app_localizations.dart';

class _Reader extends RfidReaderController {
  _Reader(this.status);
  final ReaderStatus status;

  @override
  RfidReaderState build() => RfidReaderState(status: status);
}

class _Pass extends TagRestoreController {
  _Pass() : super(TagMarkMode.deactivate);

  @override
  TagRestoreState build() => const TagRestoreState(
    phase: TagRestorePhase.done,
    tagsSeen: 2,
    items: [
      TagRestoreItem(
        fromEpc: '30360396A81665B52E975001',
        toEpc: 'FFFF0396A81665B52E975001',
        status: TagRestoreItemStatus.rewritten,
      ),
      TagRestoreItem(
        fromEpc: '30360C0000455115DDB6DBB7',
        toEpc: 'FFFF0C0000455115DDB6DBB7',
        status: TagRestoreItemStatus.failed,
        message: 'Insufficient power',
      ),
      TagRestoreItem(
        fromEpc: 'FFFF0396A81665B52E975009',
        toEpc: 'FFFF0396A81665B52E975009',
        status: TagRestoreItemStatus.alreadyDeactivated,
        productEpc: '30360396A81665B52E975009',
      ),
      TagRestoreItem(
        fromEpc: 'E2801190A5020068D7C1AB12',
        toEpc: 'E2801190A5020068D7C1AB12',
        status: TagRestoreItemStatus.cannotDeactivate,
      ),
    ],
  );
}

final _leggings = CatalogItem.create(
  barcode: '7290000000001',
  barcode1: '',
  barcode2: '',
  barcode3: '',
  name: 'Basic long leggings',
  model: '3610232',
  description: '',
  price: 89.9,
  imgUrl: '',
  lastUpdateDate: DateTime(2026),
  attrs: const {'size': '6-12M', 'color': '002 Black'},
);

final _flipFlops = CatalogItem.create(
  barcode: '8447402091007',
  barcode1: '',
  barcode2: '',
  barcode3: '',
  name: 'Beach flip-flops',
  description: '',
  price: 195,
  imgUrl: '',
  lastUpdateDate: DateTime(2026),
  attrs: const {},
);

Future<void> pumpScreen(
  WidgetTester tester, {
  ReaderStatus reader = ReaderStatus.idle,
}) async {
  tester.view.physicalSize = const Size(800, 1280);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        rfidReaderControllerProvider.overrideWith(() => _Reader(reader)),
        tagDeactivateControllerProvider.overrideWith(_Pass.new),
        // The group's catalog names the size and colour keys.
        variantFieldsProvider.overrideWithValue(
          const VariantFields(
            color: VariantField(name: 'color'),
            size: VariantField(name: 'size'),
          ),
        ),
        // The tag's own EPC (before the mark) names the product.
        tagProductProvider.overrideWith(
          (ref, epc) async => switch (epc) {
            '30360396A81665B52E975001' => _leggings,
            '30360396A81665B52E975009' => _flipFlops,
            _ => null,
          },
        ),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TagRestoreScreen(mode: TagMarkMode.deactivate),
      ),
    ),
  );
  // Let the product lookups finish.
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a tag shows its product, its EPCs and a status badge', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('Basic long leggings'), findsOneWidget);
    expect(find.text('3610232'), findsOneWidget);
    expect(find.text('6-12M'), findsOneWidget);
    expect(find.text('Black'), findsOneWidget, reason: 'its code dropped');
    // An EPC the catalog doesn't know still shows, as such (the failed tag
    // and the one that isn't a store tag).
    expect(find.text('Not in the catalog'), findsNWidgets(2));
    expect(find.text('Insufficient power'), findsOneWidget);
    // The status as a badge in the card's corner: a red ⊘ deactivated (the
    // tag is marked sold), a red ✕ failed.
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    final deactivated = tester.widget<Container>(
      find
          .ancestor(
            of: find.descendant(
              of: find.byTooltip('Deactivated'),
              matching: find.byIcon(Icons.block_rounded),
            ),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      (deactivated.decoration! as BoxDecoration).color,
      Theme.of(tester.element(find.byTooltip('Deactivated'))).colorScheme.error,
    );
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.byTooltip('Deactivated'), findsOneWidget);
    expect(find.byTooltip('Failed'), findsOneWidget);
  });

  testWidgets('an already deactivated tag shows in red, with its product', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.scrollUntilVisible(find.text('Already deactivated'), 200);

    // A red minus badge and the reason, under its single EPC.
    expect(find.byTooltip('Already deactivated'), findsOneWidget);
    expect(find.byIcon(Icons.remove_rounded), findsOneWidget);
    // One EPC line each for the tags left as they are.
    expect(find.text('EPC'), findsNWidgets(2));
    // Named by its EPC without the mark.
    expect(find.text('Beach flip-flops'), findsOneWidget);
    // A tag that isn't a store tag: left as is, with a red !.
    await tester.scrollUntilVisible(find.text("Can't be deactivated"), 200);
    expect(find.byTooltip("Can't be deactivated"), findsOneWidget);
    expect(find.byIcon(Icons.priority_high_rounded), findsOneWidget);
    // Counted apart from the tags to deactivate.
    expect(find.text('2/2'), findsNothing);
  });

  testWidgets('the reader status is in the header and Start is at the bottom', (
    tester,
  ) async {
    await pumpScreen(tester, reader: ReaderStatus.offline);

    expect(find.text('Reader not connected'), findsOneWidget);
    final start = find.widgetWithText(FilledButton, 'Start again');
    expect(start, findsOneWidget);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    // Pinned to the bottom edge, not scrolled with the list.
    expect(tester.getBottomLeft(start).dy, greaterThan(1280 - 120));
  });

  testWidgets('restore asks the catalog only once a tag is restored', (
    tester,
  ) async {
    final asked = <String>[];
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rfidReaderControllerProvider.overrideWith(
            () => _Reader(ReaderStatus.idle),
          ),
          tagRestoreControllerProvider.overrideWith(_RestorePass.new),
          tagProductProvider.overrideWith((ref, epc) async {
            asked.add(epc);
            return _leggings;
          }),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TagRestoreScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Only the restored tag's EPC was looked up.
    expect(asked, ['30360396A81665B52E975001']);
    // Restored: a green ✓.
    final restored = tester.widget<Container>(
      find
          .ancestor(
            of: find.byIcon(Icons.check_rounded),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      (restored.decoration! as BoxDecoration).color,
      const Color(0xFF1F9D55),
    );
    expect(find.text('Basic long leggings'), findsOneWidget);
    // The others show placeholders, not "not in the catalog".
    expect(find.text('Not in the catalog'), findsNothing);
  });
}

class _RestorePass extends TagRestoreController {
  _RestorePass() : super(TagMarkMode.restore);

  @override
  TagRestoreState build() => const TagRestoreState(
    phase: TagRestorePhase.rewriting,
    tagsSeen: 3,
    items: [
      TagRestoreItem(
        fromEpc: 'FFFF0396A81665B52E975001',
        toEpc: '30360396A81665B52E975001',
        status: TagRestoreItemStatus.rewritten,
      ),
      TagRestoreItem(
        fromEpc: 'FFFF0396A81665B52E975002',
        toEpc: '30360396A81665B52E975002',
      ),
      TagRestoreItem(
        fromEpc: 'FFFF0396A81665B52E975003',
        toEpc: '30360396A81665B52E975003',
        status: TagRestoreItemStatus.failed,
        message: 'Tag not found',
      ),
    ],
  );
}
