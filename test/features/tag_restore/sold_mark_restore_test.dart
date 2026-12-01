import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/detacher/domain/detacher_config.dart';
import 'package:kiosk/src/features/rfid/domain/epc_word_rewrite.dart';
import 'package:kiosk/src/features/tag_restore/domain/sold_mark_restore.dart';

void main() {
  group('first word (16 bits set to FFFF)', () {
    const codec = SoldMarkRestore(DetacherSoldMark.firstWord);

    test('restores a marked tag to 3036, whatever it was before', () {
      // Both tags from the reader after a detach (were 3036… and unknown).
      expect(
        codec.restoredEpc('FFFF0396A81665B52E9750F7'),
        '30360396A81665B52E9750F7',
      );
      expect(
        codec.restoredEpc('ffff0c0000455115ddb6dbb7'),
        '30360C0000455115DDB6DBB7',
      );
    });

    test('leaves unmarked tags alone', () {
      expect(codec.restoredEpc('30360396A81665B52E9750F7'), isNull);
      expect(codec.restoredEpc('30340396A81665B52E9750F7'), isNull);
      expect(codec.restoredEpc('CFC90396A81665B52E9750F7'), isNull);
      expect(codec.restoredEpc('FF'), isNull);
    });

    test('the rewrite turns FFFF into 3036', () {
      expect(
        codec.rewriteFor('FFFF0396A81665B52E9750F7'),
        const EpcWordRewrite(match: 'FFFF', data: '3036'),
      );
      expect(codec.rewriteFor('30360396A81665B52E9750F7'), isNull);
    });
  });

  group('filter bit', () {
    const codec = SoldMarkRestore(DetacherSoldMark.filterBit);

    test('sets the SGTIN filter back to 1', () {
      expect(
        codec.restoredEpc('30160396A81665B52E9750F7'),
        '30360396A81665B52E9750F7',
      );
      expect(
        codec.restoredEpc('30140396A81665B52E9750F7'),
        '30340396A81665B52E9750F7',
      );
      expect(
        codec.rewriteFor('30160396A81665B52E9750F7'),
        const EpcWordRewrite(match: '3016', data: '3036'),
      );
    });

    test('leaves tags with a set filter, or not SGTIN-96, alone', () {
      expect(codec.restoredEpc('30360396A81665B52E9750F7'), isNull);
      expect(codec.restoredEpc('30560396A81665B52E9750F7'), isNull);
      expect(codec.restoredEpc('FFFF0396A81665B52E9750F7'), isNull);
    });
  });
}
