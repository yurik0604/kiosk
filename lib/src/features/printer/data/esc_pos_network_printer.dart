import 'dart:async';
import 'dart:io';

import '../domain/printer_config.dart';
import '../domain/printer_hardware_status.dart';
import '../domain/receipt_document.dart';
import 'esc_pos_receipt_builder.dart';
import 'esc_pos_status.dart';
import 'receipt_printer.dart';

/// A [ReceiptPrinter] for LAN ESC/POS printers reached over a raw TCP socket
/// (RAW/JetDirect, typically port 9100) — the BTP-S80 and virtually every other
/// network receipt printer.
///
/// Each [printReceipt] opens a fresh socket, writes the ESC/POS bytes, flushes,
/// and closes. Nothing is held open between jobs, so a printer power-cycle
/// between sales can't leave a stale connection.
///
/// Before printing it runs a real-time status query ([queryStatus]) and blocks
/// on a clear hardware fault (out of paper, cover open). If the printer doesn't
/// answer the query — some port-9100 setups buffer replies — it proceeds
/// fire-and-forget, so status polling never makes printing *less* reliable.
class EscPosNetworkPrinter implements ReceiptPrinter {
  EscPosNetworkPrinter(this.config);

  final PrinterConfig config;

  /// How long to wait for the status reply bytes before assuming the printer
  /// won't answer (→ fire-and-forget).
  static const Duration _statusTimeout = Duration(milliseconds: 1200);

  @override
  Future<void> printReceipt(ReceiptDocument document) async {
    if (config.host.isEmpty) {
      throw const ReceiptPrintException('Printer address is not configured');
    }

    // Render first so a build error surfaces before we touch the socket.
    final List<int> bytes;
    try {
      final builder = await EscPosReceiptBuilder.forVendor(config.vendor);
      bytes = await builder.build(document);
    } catch (e) {
      throw ReceiptPrintException('Failed to render the receipt', cause: e);
    }

    // Pre-print gate: if the printer answers and reports a blocking fault, stop
    // before wasting paper / printing to nothing. Unknown (no reply) → proceed.
    final status = await queryStatus();
    if (status.blocksPrinting) {
      throw ReceiptPrintException(status.blockReason ?? 'Printer not ready');
    }

    Socket? socket;
    try {
      socket = await Socket.connect(
        config.host,
        config.port,
        timeout: config.connectTimeout,
      );
      socket.add(bytes);
      await socket.flush();
    } on SocketException catch (e) {
      throw ReceiptPrintException(
        'Could not reach the printer at ${config.host}:${config.port}',
        cause: e,
      );
    } on TimeoutException catch (e) {
      throw ReceiptPrintException(
        'The printer at ${config.host} did not respond',
        cause: e,
      );
    } catch (e) {
      throw ReceiptPrintException('Printing failed', cause: e);
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<PrinterHardwareStatus> queryStatus() async {
    if (config.host.isEmpty) return PrinterHardwareStatus.noReply();

    Socket? socket;
    try {
      socket = await Socket.connect(
        config.host,
        config.port,
        timeout: config.connectTimeout,
      );
    } on SocketException {
      return PrinterHardwareStatus.noReply();
    } on TimeoutException {
      return PrinterHardwareStatus.noReply();
    } catch (_) {
      return PrinterHardwareStatus.noReply();
    }

    try {
      // Collect reply bytes until the timeout elapses; the printer sends one
      // byte per query, in order (printer, offline, paper).
      final reply = <int>[];
      final done = Completer<void>();
      final sub = socket.listen(
        reply.addAll,
        onError: (_) {
          if (!done.isCompleted) done.complete();
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );

      socket.add(EscPosStatus.queryAll);
      await socket.flush();

      // Wait for data to arrive, capped by the status timeout.
      await Future.any<void>([
        done.future,
        Future<void>.delayed(_statusTimeout),
      ]);
      await sub.cancel();

      // Keep only valid status bytes, preserving order, then map positionally to
      // (printer, offline, paper). A printer that answers partially still yields
      // whatever it sent.
      final statusBytes = reply
          .where(EscPosStatus.isStatusByte)
          .toList(growable: false);
      return EscPosStatus.decode(
        printer: statusBytes.isNotEmpty ? statusBytes[0] : null,
        offline: statusBytes.length > 1 ? statusBytes[1] : null,
        paper: statusBytes.length > 2 ? statusBytes[2] : null,
      );
    } catch (_) {
      return PrinterHardwareStatus.noReply();
    } finally {
      socket.destroy();
    }
  }
}
