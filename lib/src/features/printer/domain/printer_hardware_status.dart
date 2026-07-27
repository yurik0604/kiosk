/// A decoded snapshot of the printer's real-time hardware state, obtained by
/// sending ESC/POS real-time status queries (`DLE EOT n`) and decoding the
/// reply bytes.
///
/// Fields are three-valued via nullability: `true`/`false` when the printer
/// answered that query, `null` when it didn't reply (some port-9100 setups
/// buffer/drop the response). [answered] is false when nothing came back at all
/// — in which case callers fall back to fire-and-forget printing.
class PrinterHardwareStatus {
  const PrinterHardwareStatus({
    this.online,
    this.coverOpen,
    this.paperOut,
    this.paperLow,
    this.error,
    required this.answered,
  });

  /// The printer didn't respond to any status query (assume-OK / fire-and-forget
  /// territory).
  factory PrinterHardwareStatus.noReply() =>
      const PrinterHardwareStatus(answered: false);

  /// Printer reports it is online (not offline/held).
  final bool? online;

  /// The cover/roll door is open.
  final bool? coverOpen;

  /// Paper roll is exhausted (paper-end sensor).
  final bool? paperOut;

  /// Paper roll is near its end (near-end sensor); still prints but should be
  /// replaced soon.
  final bool? paperLow;

  /// A mechanical/auto-recoverable error is asserted (cutter jam, etc.).
  final bool? error;

  /// Whether the printer answered at least one status query.
  final bool answered;

  /// True when the printer is answering AND reports a condition that would
  /// prevent a clean print (offline, cover open, out of paper, or error).
  bool get blocksPrinting =>
      answered &&
      ((online == false) ||
          (coverOpen == true) ||
          (paperOut == true) ||
          (error == true));

  /// True when everything the printer reported is healthy. False if it didn't
  /// answer (unknown) or reported a blocking condition.
  bool get isHealthy => answered && !blocksPrinting;

  /// A short human-readable reason a print is blocked, or null when nothing is
  /// wrong / unknown. Ordered by severity.
  String? get blockReason {
    if (!answered) return null;
    if (paperOut == true) return 'Out of paper';
    if (coverOpen == true) return 'Cover is open';
    if (online == false) return 'Printer is offline';
    if (error == true) return 'Printer error (check the printer)';
    return null;
  }

  /// A non-blocking advisory (e.g. paper low), or null.
  String? get advisory {
    if (paperLow == true) return 'Paper is running low';
    return null;
  }

  @override
  String toString() => 'PrinterHardwareStatus(answered: $answered, '
      'online: $online, coverOpen: $coverOpen, paperOut: $paperOut, '
      'paperLow: $paperLow, error: $error)';
}
