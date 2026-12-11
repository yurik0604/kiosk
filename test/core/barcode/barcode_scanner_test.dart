import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/core/barcode/barcode_burst_decoder.dart';
import 'package:kiosk/src/core/barcode/barcode_scanner_service.dart';
import 'package:kiosk/src/core/widgets/barcode_scanner_listener.dart';

/// Feeds [text] as key-downs [gap] apart from [start], optionally ending with
/// Enter; returns the time after the last key.
Duration _type(
  BarcodeBurstDecoder decoder,
  String text, {
  Duration start = Duration.zero,
  Duration gap = const Duration(milliseconds: 10),
  bool enter = true,
}) {
  var t = start;
  for (final char in text.split('')) {
    decoder.handleKey(
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyA,
        logicalKey: LogicalKeyboardKey.keyA,
        character: char,
        timeStamp: t,
      ),
    );
    t += gap;
  }
  if (enter) {
    decoder.handleKey(
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.enter,
        logicalKey: LogicalKeyboardKey.enter,
        timeStamp: t,
      ),
    );
  }
  return t;
}

void main() {
  group('BarcodeBurstDecoder', () {
    test('a fast burst ended by Enter is one scan', () {
      final scans = <String>[];
      final decoder = BarcodeBurstDecoder(onScan: scans.add);
      addTearDown(decoder.dispose);

      final end = _type(decoder, '7290000000017');
      _type(decoder, 'ABC-99', start: end + const Duration(seconds: 1));

      expect(scans, ['7290000000017', 'ABC-99']);
    });

    test('human-speed typing never adds up to a scan', () {
      final scans = <String>[];
      final decoder = BarcodeBurstDecoder(onScan: scans.add);
      addTearDown(decoder.dispose);

      _type(decoder, '123456', gap: const Duration(milliseconds: 400));

      expect(scans, isEmpty);
    });

    test('a burst shorter than minLength is dropped', () {
      final scans = <String>[];
      final decoder = BarcodeBurstDecoder(onScan: scans.add, minLength: 4);
      addTearDown(decoder.dispose);

      _type(decoder, '123');

      expect(scans, isEmpty);
    });

    test('a scanner without a terminator is committed after quiet', () async {
      final scans = <String>[];
      final decoder = BarcodeBurstDecoder(
        onScan: scans.add,
        idleFlush: const Duration(milliseconds: 10),
      );
      addTearDown(decoder.dispose);

      _type(decoder, 'NO-ENTER-1', enter: false);
      expect(scans, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(scans, ['NO-ENTER-1']);
    });
  });

  group('BarcodeScannerService', () {
    test('the latest claim gets the scan; releasing hands it back', () {
      final service = BarcodeScannerService();
      final cart = <String>[];
      final dialog = <String>[];

      final cartClaim = service.claim(cart.add);
      service.deliver('A1');
      final dialogClaim = service.claim(dialog.add);
      service.deliver('B2');
      dialogClaim
        ..release()
        ..release(); // idempotent
      service.deliver('C3');
      cartClaim.release();
      service.deliver('D4'); // no claim: dropped

      expect(cart, ['A1', 'C3']);
      expect(dialog, ['B2']);
    });

    test('an older claim released first leaves the newer one in charge', () {
      final service = BarcodeScannerService();
      final older = <String>[];
      final newer = <String>[];

      final olderClaim = service.claim(older.add);
      service.claim(newer.add);
      olderClaim.release();
      service.deliver('X9');

      expect(older, isEmpty);
      expect(newer, ['X9']);
    });
  });

  testWidgets('BarcodeScannerListener receives scans while mounted', (
    tester,
  ) async {
    final service = BarcodeScannerService();
    final scans = <String>[];
    final show = ValueNotifier(true);
    addTearDown(show.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [barcodeScannerServiceProvider.overrideWithValue(service)],
        child: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (_, visible, _) => visible
              ? BarcodeScannerListener(
                  onScan: scans.add,
                  child: const SizedBox.shrink(),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );

    service.deliver('IN-TREE');
    show.value = false;
    await tester.pump();
    service.deliver('GONE');

    expect(scans, ['IN-TREE']);
  });
}
