import '../../rfid/domain/epc_word_rewrite.dart';

/// Which way a tag-mark screen rewrites tags: [restore] takes the sold mark off
/// (tags become reusable); [deactivate] puts it on (tags read as sold, as a
/// sold tag is left — whether the detacher or the reader marked it at the end
/// of the payment).
enum TagMarkMode { restore, deactivate }

/// The rewrite one [TagMarkMode] makes to a tag's first EPC word.
abstract interface class TagMarkCodec {
  /// The EPC [epc] ends up with; null when this rewrite doesn't apply to it.
  String? rewrittenEpc(String epc);

  /// The first-word rewrite for [epc]; null when it doesn't apply to it.
  EpcWordRewrite? rewriteFor(String epc);
}
