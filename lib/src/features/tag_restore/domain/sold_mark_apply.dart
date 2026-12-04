import '../../detacher/domain/detacher_config.dart';
import '../../rfid/domain/epc_word_rewrite.dart';
import 'sold_mark_restore.dart';
import 'tag_mark_codec.dart';

/// Puts the detacher's sold mark on a tag — what [SoldMarkRestore] undoes.
///
/// Only tags the restore would bring back EXACTLY are marked, so the two undo
/// each other:
/// - [DetacherSoldMark.firstWord]: a tag whose first EPC word is
///   [SoldMarkRestore.originalFirstWord] (`3036…`) gets `FFFF…`.
/// - [DetacherSoldMark.filterBit]: an SGTIN-96 with filter value 1 (`3036…`)
///   gets filter 0 (`3016…`).
///
/// Tags already marked, and tags the restore couldn't return to their EPC (any
/// other first word), are left alone.
class SoldMarkApply implements TagMarkCodec {
  const SoldMarkApply(this.mark);

  final DetacherSoldMark mark;

  static const _soldFirstWord = 0xFFFF;

  /// The SGTIN filter's lowest bit within the first EPC word (EPC bit 10).
  static const _filterBit = 0x0020;

  /// [word] — a tag's first EPC word — marked, or null when it isn't markable.
  int? _markedWord(int word) => switch (mark) {
    DetacherSoldMark.firstWord =>
      word == SoldMarkRestore.originalFirstWord ? _soldFirstWord : null,
    // An SGTIN-96 (header 0x30) with filter value 1, as items carry.
    DetacherSoldMark.filterBit =>
      word >> 8 == 0x30 && word & 0x00E0 == _filterBit
          ? word & ~_filterBit
          : null,
  };

  @override
  String? rewrittenEpc(String epc) {
    final word = _firstWord(epc);
    final marked = word == null ? null : _markedWord(word);
    if (marked == null) return null;
    return _hexWord(marked) + epc.substring(4).toUpperCase();
  }

  @override
  EpcWordRewrite? rewriteFor(String epc) {
    final word = _firstWord(epc);
    final marked = word == null ? null : _markedWord(word);
    if (marked == null) return null;
    return EpcWordRewrite(match: _hexWord(word!), data: _hexWord(marked));
  }

  static int? _firstWord(String epc) =>
      epc.length < 4 ? null : int.tryParse(epc.substring(0, 4), radix: 16);

  static String _hexWord(int word) =>
      word.toRadixString(16).padLeft(4, '0').toUpperCase();
}
