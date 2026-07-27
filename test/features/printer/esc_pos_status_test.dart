import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/printer/data/esc_pos_status.dart';

void main() {
  // The fixed-bit "all healthy" DLE EOT reply: bit1=1, bit4=1 → 0x12.
  const ok = 0x12;

  group('isStatusByte', () {
    test('accepts a well-formed reply (bit0=0, bit4=1)', () {
      expect(EscPosStatus.isStatusByte(0x12), isTrue);
      expect(EscPosStatus.isStatusByte(0x16), isTrue); // cover open
    });

    test('rejects bytes that are not status replies', () {
      expect(EscPosStatus.isStatusByte(0x00), isFalse); // bit4 not set
      expect(EscPosStatus.isStatusByte(0x13), isFalse); // bit0 set
      expect(EscPosStatus.isStatusByte(0x41), isFalse); // 'A' echoed data
    });
  });

  group('decode', () {
    test('all-healthy replies → online, no faults', () {
      final s = EscPosStatus.decode(printer: ok, offline: ok, paper: ok);
      expect(s.answered, isTrue);
      expect(s.online, isTrue);
      expect(s.coverOpen, isFalse);
      expect(s.paperOut, isFalse);
      expect(s.paperLow, isFalse);
      expect(s.isHealthy, isTrue);
      expect(s.blocksPrinting, isFalse);
      expect(s.blockReason, isNull);
    });

    test('paper-end (DLE EOT 4 bits 5|6) → paperOut, blocks printing', () {
      final s = EscPosStatus.decode(paper: ok | 0x60); // 0x72
      expect(s.paperOut, isTrue);
      expect(s.blocksPrinting, isTrue);
      expect(s.blockReason, 'Out of paper');
    });

    test('paper near-end (bits 2|3) → paperLow advisory, not blocking', () {
      final s = EscPosStatus.decode(paper: ok | 0x0C); // 0x1E
      expect(s.paperOut, isFalse);
      expect(s.paperLow, isTrue);
      expect(s.blocksPrinting, isFalse);
      expect(s.advisory, 'Paper is running low');
    });

    test('paper fully out does not also flag "low"', () {
      // Both near-end and end bits set (common when fully out).
      final s = EscPosStatus.decode(paper: ok | 0x60 | 0x0C);
      expect(s.paperOut, isTrue);
      expect(s.paperLow, isFalse);
    });

    test('cover open (DLE EOT 2 bit 2) → blocks printing', () {
      final s = EscPosStatus.decode(offline: ok | 0x04); // 0x16
      expect(s.coverOpen, isTrue);
      expect(s.blocksPrinting, isTrue);
      expect(s.blockReason, 'Cover is open');
    });

    test('offline (DLE EOT 1 bit 3) → blocks printing', () {
      final s = EscPosStatus.decode(printer: ok | 0x08); // 0x1A
      expect(s.online, isFalse);
      expect(s.blocksPrinting, isTrue);
    });

    test('mechanical/cutter error (DLE EOT 2 bit 6) → error flag', () {
      final s = EscPosStatus.decode(offline: ok | 0x40); // 0x52
      expect(s.error, isTrue);
      expect(s.blocksPrinting, isTrue);
    });

    test('no bytes at all → noReply / unknown', () {
      final s = EscPosStatus.decode();
      expect(s.answered, isFalse);
      expect(s.isHealthy, isFalse);
      expect(s.blocksPrinting, isFalse); // unknown never blocks
      expect(s.blockReason, isNull);
    });

    test('non-status junk bytes are ignored (treated as unknown)', () {
      final s = EscPosStatus.decode(printer: 0x41, offline: 0x00, paper: 0x13);
      expect(s.answered, isFalse);
      expect(s.blocksPrinting, isFalse);
    });

    test('paper-end reported blocks even if printer/offline missing', () {
      final s = EscPosStatus.decode(paper: ok | 0x60);
      expect(s.answered, isTrue);
      expect(s.blocksPrinting, isTrue);
    });
  });
}
