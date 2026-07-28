import '../domain/cart_activation.dart';
import '../domain/reader_config.dart';
import '../domain/reader_event.dart';
import '../domain/reader_status.dart';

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

  /// Release all resources. After [dispose] the instance is unusable.
  Future<void> dispose();
}
