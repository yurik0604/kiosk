import '../domain/printer_hardware_status.dart';

/// ESC/POS real-time status: command bytes to send and a decoder for the reply
/// bytes. Isolated from the socket transport so the bit-decoding is pure and
/// unit-testable.
///
/// Reference: Epson ESC/POS `DLE EOT n` "Transmit real-time status". Each query
/// returns exactly one byte. Bit 0 and bit 4 are fixed (0 and 1 respectively) on
/// every reply, which is used here to sanity-check that a byte is a real status
/// response and not stray print data echoed back.
class EscPosStatus {
  const EscPosStatus._();

  /// `DLE EOT 1` — printer status (online/offline).
  static const List<int> queryPrinter = [0x10, 0x04, 0x01];

  /// `DLE EOT 2` — offline cause (cover open, mechanical/cutter error).
  static const List<int> queryOffline = [0x10, 0x04, 0x02];

  /// `DLE EOT 4` — paper-roll sensor (near-end, paper-end).
  static const List<int> queryPaper = [0x10, 0x04, 0x04];

  /// All three queries back-to-back. Replies come in the same order, one byte
  /// each.
  static List<int> get queryAll =>
      [...queryPrinter, ...queryOffline, ...queryPaper];

  /// A well-formed `DLE EOT` reply always has bit 0 = 0 and bit 4 = 1
  /// (0b___1___0 mask). Guards against decoding non-status bytes.
  static bool isStatusByte(int b) => (b & 0x01) == 0 && (b & 0x10) == 0x10;

  /// Decode the three reply bytes (printer, offline, paper) into a
  /// [PrinterHardwareStatus]. Any byte may be null when that specific reply was
  /// missing; when all three are null the result is [PrinterHardwareStatus.noReply].
  static PrinterHardwareStatus decode({
    int? printer,
    int? offline,
    int? paper,
  }) {
    if (printer == null && offline == null && paper == null) {
      return PrinterHardwareStatus.noReply();
    }

    // DLE EOT 1: bit 3 (0x08) set → offline.
    final bool? online =
        (printer != null && isStatusByte(printer)) ? (printer & 0x08) == 0 : null;

    // DLE EOT 2: bit 2 (0x04) cover open; bits 5|6 (0x60) mechanical/cutter error.
    bool? coverOpen;
    bool? mechError;
    if (offline != null && isStatusByte(offline)) {
      coverOpen = (offline & 0x04) != 0;
      mechError = (offline & 0x40) != 0; // auto-recoverable / cutter error
    }

    // DLE EOT 4: bits 5|6 (0x60) paper-end; bits 2|3 (0x0C) paper near-end.
    bool? paperOut;
    bool? paperLow;
    if (paper != null && isStatusByte(paper)) {
      paperOut = (paper & 0x60) == 0x60;
      // near-end is also asserted when fully out; only surface "low" when not
      // already "out" so the two flags don't both light up.
      paperLow = !(paperOut) && ((paper & 0x0C) == 0x0C);
    }

    final answered =
        online != null || coverOpen != null || paperOut != null;

    return PrinterHardwareStatus(
      online: online,
      coverOpen: coverOpen,
      paperOut: paperOut,
      paperLow: paperLow,
      error: mechError,
      answered: answered,
    );
  }
}
