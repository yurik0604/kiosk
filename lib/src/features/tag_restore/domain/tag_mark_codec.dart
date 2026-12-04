import '../../rfid/domain/epc_word_rewrite.dart';

/// Which way a tag-mark screen rewrites tags: [restore] takes the detacher's
/// sold mark off (tags become reusable); [deactivate] puts it on (tags read as
/// sold, as the detacher leaves them).
enum TagMarkMode { restore, deactivate }

/// The rewrite one [TagMarkMode] makes to a tag's first EPC word.
abstract interface class TagMarkCodec {
  /// The EPC [epc] ends up with; null when this rewrite doesn't apply to it.
  String? rewrittenEpc(String epc);

  /// The first-word rewrite for [epc]; null when it doesn't apply to it.
  EpcWordRewrite? rewriteFor(String epc);
}
