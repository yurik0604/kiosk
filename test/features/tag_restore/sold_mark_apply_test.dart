import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_config.dart';
import 'package:kiosk/src/features/rfid/domain/epc_word_rewrite.dart';
import 'package:kiosk/src/features/tag_restore/domain/sold_mark_apply.dart';
import 'package:kiosk/src/features/tag_restore/domain/sold_mark_restore.dart';

void main() {
  group('first-word mark', () {
    const codec = SoldMarkApply(DetacherSoldMark.firstWord);

    test('a 3036… tag gets FFFF…, the rest of the EPC kept', () {
      expect(
        codec.rewrittenEpc('30360396a81665b52e9750f7'),
        'FFFF0396A81665B52E9750F7',
      );
      expect(
        codec.rewriteFor('30360396A81665B52E9750F7'),
        const EpcWordRewrite(match: '3036', data: 'FFFF'),
      );
    });

    test('marked tags and tags restore could not bring back are left', () {
      expect(codec.rewrittenEpc('FFFF0396A81665B52E9750F7'), isNull);
      expect(codec.rewrittenEpc('30340396A81665B52E9750F7'), isNull);
      expect(codec.rewrittenEpc('E2801190A5020068D7C1AB12'), isNull);
      expect(codec.rewrittenEpc('30'), isNull);
    });
  });

  group('filter-bit mark', () {
    const codec = SoldMarkApply(DetacherSoldMark.filterBit);

    test('an SGTIN-96 with filter 1 gets filter 0', () {
      expect(
        codec.rewrittenEpc('30360396A81665B52E9750F7'),
        '30160396A81665B52E9750F7',
      );
      expect(
        codec.rewriteFor('30340396A81665B52E9750F7'),
        const EpcWordRewrite(match: '3034', data: '3014'),
      );
    });

    test('other filters, other headers and marked tags are left', () {
      expect(codec.rewrittenEpc('30160396A81665B52E9750F7'), isNull);
      expect(codec.rewrittenEpc('30560396A81665B52E9750F7'), isNull);
      expect(codec.rewrittenEpc('FFFF0396A81665B52E9750F7'), isNull);
    });
  });

  test('restore undoes a deactivation exactly, for either mark', () {
    for (final mark in DetacherSoldMark.values) {
      for (final epc in [
        '30360396A81665B52E9750F7',
        '30340C0000455115DDB6DBB7',
      ]) {
        final marked = SoldMarkApply(mark).rewrittenEpc(epc);
        if (marked == null) continue;
        expect(SoldMarkRestore(mark).restoredEpc(marked), epc, reason: '$mark');
      }
    }
  });
}
