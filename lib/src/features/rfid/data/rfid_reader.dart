import '../domain/cart_activation.dart';
import '../domain/epc_word_rewrite.dart';
import '../domain/reader_config.dart';
import '../domain/reader_event.dart';
import '../domain/reader_status.dart';
import '../domain/tag_write_result.dart';

/// Vendor-agnostic RFID reader interface.
///
/// One [RfidReader] instance represents one physical reader. Implementations
/// route to the appropriate native plugin (LLRP socket, vendor SDK, ...).
abstract class RfidReader {
  /// Stable id of the underlying vendor driver. Used for diagnostics.
  String get vendorId;

  /// Last known status. Cheap to read; the authoritative stream is [events].
  ReaderStatus get status;

  /// Unified event stream: status changes, tag reports, errors.
  Stream<ReaderEvent> get events;

  /// Open the transport and prepare the reader. Idempotent: calling it while
  /// already connected is a no-op unless [config] differs.
  Future<void> connect(ReaderConfig config);

  /// Stop reading (if active) and close the transport.
  Future<void> disconnect();

  /// Abort an in-flight [connect] attempt without waiting out the connect
  /// timeout. No-op if no connect is in progress.
  Future<void> cancelConnect();

  /// Start the inventory ROSpec / SDK read loop.
  ///
  /// When [activation] is active (enabled with positive read/idle windows), the
  /// native driver duty-cycles the read (read [CartActivation.readMs] ms, pause
  /// [CartActivation.idleMs] ms, repeat). When null or disabled the reader reads
  /// continuously (historical behavior).
  Future<void> startInventory([CartActivation? activation]);

  /// Stop the inventory ROSpec / SDK read loop. Stays connected.
  Future<void> stopInventory();

  /// Write one 16-bit word into the EPC memory bank of each tag in [epcs],
  /// deactivating them (the post-payment "mark sold" op).
  ///
  /// For each EPC the reader runs a targeted `C1G2Write` OpSpec that overwrites
  /// word [wordPointer] (default 2 — the SGTIN header) with [hexWord] (4 hex
  /// chars, e.g. `"1111"`). Returns one [TagWriteResult] per input EPC, in the
  /// same order. Inventory is paused for the duration and resumed afterward.
  ///
  /// Only meaningful on readers that support LLRP AccessSpec writes; others
  /// throw [UnimplementedError].
  Future<List<TagWriteResult>> writeEpcWord(
    List<String> epcs, {
    required String hexWord,
    int wordPointer = 2,
  });

  /// Release all resources. After [dispose] the instance is unusable.
  /// Rewrite one EPC word on every matching tag in the field in ONE parallel
  /// pass: each [rewrites] entry turns tags whose word at [wordPointer] equals
  /// its `match` into its `data`. Returns once every [expected] EPC is
  /// rewritten or after [window]; each tag's outcome is also emitted on
  /// [events] as a `ReaderWriteEvent` as it happens.
  ///
  /// Results cover every [expected] EPC (unseen → not found) plus any other
  /// tag the rewrites matched.
  Future<List<TagWriteResult>> rewriteEpcWords(
    List<EpcWordRewrite> rewrites, {
    required Set<String> expected,
    int wordPointer = 2,
    Duration window = const Duration(seconds: 5),
  });

  Future<void> dispose();
}
