import '../../detacher/domain/detacher_config.dart';
import '../../rfid/domain/epc_word_rewrite.dart';
import 'tag_mark_codec.dart';

/// Undoes the sold mark a detacher wrote on a tag.
///
/// - [DetacherSoldMark.firstWord]: the detacher sets the whole first EPC word
///   to ones (`3036…` → `FFFF…`, observed on hardware). The original word is
///   gone, so a marked tag is always restored to [originalFirstWord].
/// - [DetacherSoldMark.filterBit]: an SGTIN-96 with filter value 0 gets its
///   filter set back to 1 (`3016…` → `3036…`).
class SoldMarkRestore implements TagMarkCodec {
  const SoldMarkRestore(this.mark);

  final DetacherSoldMark mark;

  /// The first EPC word a first-word-marked tag gets back: the SGTIN-96 header
  /// word of this store's tags.
  static const originalFirstWord = 0x3036;

  /// The first EPC word of a tag the detacher marked with the first word.
  static const _soldFirstWord = 0xFFFF;

  /// The SGTIN filter's lowest bit within the first EPC word (EPC bit 10).
  static const _filterBit = 0x0020;

  /// [word] — a tag's first EPC word — restored, or null when it isn't marked.
  int? _restoredWord(int word) => switch (mark) {
    DetacherSoldMark.firstWord =>
      word == _soldFirstWord ? originalFirstWord : null,
    // An SGTIN-96 (header 0x30) with filter value 0; items carry filter 1.
    DetacherSoldMark.filterBit =>
      word >> 8 == 0x30 && word & 0x00E0 == 0 ? word | _filterBit : null,
  };

  @override
  String? rewrittenEpc(String epc) => restoredEpc(epc);

  /// The EPC [epc] gets back; null when it isn't marked.
  String? restoredEpc(String epc) {
    final word = _firstWord(epc);
    final restored = word == null ? null : _restoredWord(word);
    if (restored == null) return null;
    return _hexWord(restored) + epc.substring(4).toUpperCase();
  }

  /// The first-word rewrite that restores [epc]; null when it isn't marked.
  @override
  EpcWordRewrite? rewriteFor(String epc) {
    final word = _firstWord(epc);
    final restored = word == null ? null : _restoredWord(word);
    if (restored == null) return null;
    return EpcWordRewrite(match: _hexWord(word!), data: _hexWord(restored));
  }

  static int? _firstWord(String epc) =>
      epc.length < 4 ? null : int.tryParse(epc.substring(0, 4), radix: 16);

  static String _hexWord(int word) =>
      word.toRadixString(16).padLeft(4, '0').toUpperCase();
}
