import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/catalog/data/catalog_repository.dart';
import 'package:kiosk/src/features/catalog/domain/catalog_item.dart';
import 'package:kiosk/src/features/group/data/group_controller.dart';
import 'package:kiosk/src/features/group/domain/group.dart';
import 'package:kiosk/src/features/group/domain/group_state.dart';
import 'package:kiosk/src/features/rfid/data/encoding/barcode_converter.dart';
import 'package:kiosk/src/features/rfid/data/rfid_reader_controller.dart';
import 'package:kiosk/src/features/rfid/data/tag_processing/tag_processing_coordinator.dart';
import 'package:kiosk/src/features/rfid/domain/reader_event.dart';
import 'package:kiosk/src/features/rfid/domain/reader_status.dart';
import 'package:kiosk/src/features/tag_restore/data/tag_product.dart';

class _Group extends GroupController {
  _Group(this._state);
  final GroupStateData _state;

  @override
  GroupStateData build() => _state;
}

class _Reader extends RfidReaderController {
  final bus = StreamController<ReaderEvent>.broadcast();

  @override
  RfidReaderState build() => const RfidReaderState(status: ReaderStatus.idle);

  @override
  Stream<ReaderEvent> get events => bus.stream;
}

/// Answers only for [known]; records every barcode asked.
class _Catalog implements CatalogRepository {
  _Catalog(this.known);
  final Map<String, CatalogItem> known;
  final asked = <String>[];

  @override
  CatalogItem? findByBarcode(String barcode) {
    asked.add(barcode);
    return known[barcode];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A GS1 tag of the demo catalog (decodes to 8447402091007).
const _epc = '30360396A808E3340F473621';
const _barcode = '8447402091007';

Group _group(Map<String, dynamic> settings) => Group.fromJson({
  'id': 1,
  'name': 'Demo',
  'group_settings': settings,
});

void main() {
  late _Catalog catalog;

  ProviderContainer container(GroupStateData group) {
    final c = ProviderContainer(
      overrides: [
        groupControllerProvider.overrideWith(() => _Group(group)),
        rfidReaderControllerProvider.overrideWith(_Reader.new),
        catalogRepositoryProvider.overrideWithValue(catalog),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    // As on the staff screens: no shopping session has run yet.
    BarcodeConverterFactory.clearCache();
    catalog = _Catalog({});
  });

  test("decodes with the cart's pipeline and finds the product", () async {
    final flipFlops = CatalogItem(barcode: _barcode, name: 'Beach flip-flops');
    catalog = _Catalog({_barcode: flipFlops});
    final c = container(
      GroupStateData.ready(_group({'encoding_standard': 'gs1'})),
    );

    expect(await c.read(tagProductProvider(_epc).future), same(flipFlops));
    expect(catalog.asked, [_barcode]);
  });

  test('decoding never reaches the cart', () async {
    final c = container(
      GroupStateData.ready(_group({'encoding_standard': 'gs1'})),
    );
    final coordinator = c.read(tagProcessingCoordinatorProvider.notifier);
    final broadcast = <Object>[];
    final sub = coordinator.processedTags.listen(broadcast.add);
    addTearDown(sub.cancel);

    await c.read(tagProductProvider(_epc).future);
    await Future<void>.delayed(Duration.zero);

    expect(broadcast, isEmpty);
  });

  test("the group filter applies: another company's tag is no product", () async {
    final c = container(
      GroupStateData.ready(
        _group({
          'encoding_standard': 'gs1',
          'customer_prefixes': ['7290000'],
        }),
      ),
    );

    expect(await c.read(tagProductProvider(_epc).future), isNull);
    expect(catalog.asked, isEmpty);
  });

  test('a barcode the catalog lacks is no product', () async {
    final c = container(
      GroupStateData.ready(_group({'encoding_standard': 'gs1'})),
    );

    expect(await c.read(tagProductProvider(_epc).future), isNull);
    expect(catalog.asked, [_barcode]);
  });
}
