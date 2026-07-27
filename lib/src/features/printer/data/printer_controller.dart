import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/printer_config.dart';
import '../domain/printer_hardware_status.dart';
import '../domain/receipt_document.dart';
import 'receipt_printer.dart';
import 'receipt_printer_factory.dart';

/// Lifecycle status of the receipt printer, surfaced in the settings screen.
enum PrinterStatus {
  /// No usable config yet (no host).
  unconfigured,

  /// Configured and idle — ready to print.
  ready,

  /// A print job is in flight (e.g. the test receipt).
  printing,

  /// The last print failed; see [PrinterState.lastError].
  error,
}

class PrinterState {
  const PrinterState({
    required this.status,
    this.config,
    this.lastError,
    this.hardware,
  });

  factory PrinterState.initial() =>
      const PrinterState(status: PrinterStatus.unconfigured);

  final PrinterStatus status;
  final PrinterConfig? config;
  final String? lastError;

  /// The last hardware status snapshot from [PrinterController.refreshStatus],
  /// or null if never queried. Null/`answered:false` → unknown.
  final PrinterHardwareStatus? hardware;

  bool get isConfigured => config?.isConfigured ?? false;

  PrinterState copyWith({
    PrinterStatus? status,
    PrinterConfig? config,
    String? lastError,
    PrinterHardwareStatus? hardware,
    bool clearError = false,
    bool clearHardware = false,
  }) {
    return PrinterState(
      status: status ?? this.status,
      config: config ?? this.config,
      lastError: clearError ? null : (lastError ?? this.lastError),
      hardware: clearHardware ? null : (hardware ?? this.hardware),
    );
  }
}

final receiptPrinterFactoryProvider = Provider<ReceiptPrinterFactory>(
  (_) => const ReceiptPrinterFactory(),
);

final printerControllerProvider =
    NotifierProvider<PrinterController, PrinterState>(PrinterController.new);

/// Single source of truth for the active receipt printer's runtime config.
///
/// Mirrors [RfidReaderController]'s model: the server config
/// (`kiosk.printer_config`) is the source of truth and is loaded on every boot
/// via [initFromServer]; local [applyConfig] changes from the settings screen
/// are runtime-only and do NOT survive a restart.
class PrinterController extends Notifier<PrinterState> {
  final Logger _log = AppLogger.instance;

  @override
  PrinterState build() => PrinterState.initial();

  ReceiptPrinterFactory get _factory =>
      ref.read(receiptPrinterFactoryProvider);

  /// Initialize the printer from the kiosk's server `printer_config`. The server
  /// always wins, overriding any prior runtime state on every boot.
  Future<void> initFromServer(PrinterConfig config) async {
    applyConfig(config);
    if (!config.isConfigured) {
      _log.i('Printer: server printer_config has no host; unconfigured');
    } else {
      _log.i('Printer: initialized from server (${config.host}:${config.port})');
    }
  }

  /// Apply [config] to the current runtime only (the settings-screen SAVE path).
  /// Does not persist — the next boot re-loads from the server. Clears any stale
  /// hardware snapshot since it belonged to the previous config.
  void applyConfig(PrinterConfig config) {
    state = state.copyWith(
      config: config,
      status: config.isConfigured
          ? PrinterStatus.ready
          : PrinterStatus.unconfigured,
      clearError: true,
      clearHardware: true,
    );
  }

  /// Query the printer's live hardware state (paper / cover / error) and store
  /// it on [PrinterState.hardware]. Returns the snapshot. Never throws — an
  /// unreachable/non-answering printer yields a no-reply status (unknown).
  Future<PrinterHardwareStatus> refreshStatus() async {
    final printer = _buildPrinter();
    if (printer == null) {
      final unknown = PrinterHardwareStatus.noReply();
      state = state.copyWith(hardware: unknown);
      return unknown;
    }
    final hw = await printer.queryStatus();
    state = state.copyWith(hardware: hw);
    return hw;
  }

  /// Build the transport for the current config, or null when unconfigured.
  ReceiptPrinter? _buildPrinter() {
    final cfg = state.config;
    if (cfg == null || !cfg.isConfigured) return null;
    return _factory.create(cfg);
  }

  /// Print [document] on the active printer. Throws when unconfigured or on a
  /// transport failure; updates [PrinterStatus] around the attempt.
  Future<void> print(ReceiptDocument document) async {
    final printer = _buildPrinter();
    if (printer == null) {
      throw const ReceiptPrintException('No printer is configured');
    }
    state = state.copyWith(status: PrinterStatus.printing, clearError: true);
    try {
      await printer.printReceipt(document);
      state = state.copyWith(status: PrinterStatus.ready);
    } catch (e) {
      _log.w('Printer: print failed: $e');
      state = state.copyWith(
        status: PrinterStatus.error,
        lastError: e is ReceiptPrintException ? e.message : e.toString(),
      );
      rethrow;
    }
  }
}
