import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../domain/printer_vendor.dart';
import '../domain/receipt_language.dart';
import '../domain/receipt_layout.dart';

/// A 1-bit image: [width] × [height] dots, rows packed 8 dots per byte, most
/// significant bit first, 1 = black (ESC/POS raster format).
class ReceiptBitmap {
  const ReceiptBitmap(this.width, this.height, this.bits);

  final int width;
  final int height;
  final Uint8List bits;

  int get bytesPerRow => width ~/ 8;

  /// Whether the dot at ([x], [y]) is black.
  bool isBlack(int x, int y) =>
      bits[y * bytesPerRow + x ~/ 8] & (0x80 >> (x % 8)) != 0;
}

/// Draws a receipt layout with Flutter's text engine into a [ReceiptBitmap]
/// for printers to print as an image.
///
/// Used for receipt languages the printer's latin1 text mode can't print
/// (Hebrew): the engine shapes the glyphs with the device's fonts and lays
/// out right-to-left text mixed with numbers by the Unicode bidi rules, so
/// the paper reads exactly as the on-screen preview.
class ReceiptRasterizer {
  const ReceiptRasterizer({required this.widthDots, required this.direction})
    : assert(widthDots % 8 == 0, 'widthDots must be whole bytes');

  /// Printable width in dots (576 on 80mm paper at 203 DPI).
  final int widthDots;

  /// The receipt language's direction: in RTL, "start" is the right side.
  final TextDirection direction;

  static const double _margin = 8;
  static const double _indent = 24;
  static const double _gap = 16;
  static const double _ruleHeight = 20;

  /// Black below this luminance (0–255); a little above half keeps the
  /// anti-aliased edges of thin strokes, so text prints solid.
  static const int _threshold = 160;

  double get _contentWidth => widthDots - 2 * _margin;

  bool get _rtl => direction == TextDirection.rtl;

  Future<ReceiptBitmap> render(List<ReceiptRow> rows) async {
    final blocks = [for (final row in rows) _layout(row)];
    final height =
        (blocks.fold<double>(0, (h, b) => h + b.height) + 2 * _margin).ceil();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(
        Rect.fromLTWH(0, 0, widthDots.toDouble(), height.toDouble()),
        Paint()..color = const Color(0xFFFFFFFF),
      );
    var y = _margin;
    for (final block in blocks) {
      block.paint(canvas, y);
      y += block.height;
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(widthDots, height);
    picture.dispose();
    try {
      final rgba = await image.toByteData();
      if (rgba == null) throw StateError('the receipt image has no pixels');
      return _pack(rgba, widthDots, height);
    } finally {
      image.dispose();
    }
  }

  _Block _layout(ReceiptRow row) => switch (row) {
    ReceiptRuleRow() => _Block(_ruleHeight, (canvas, y) {
      final paint = Paint()
        ..color = const Color(0xFF000000)
        ..strokeWidth = 2;
      final mid = y + _ruleHeight / 2;
      for (var x = _margin; x < widthDots - _margin; x += 14) {
        canvas.drawLine(Offset(x, mid), Offset(x + 8, mid), paint);
      }
    }),
    ReceiptTextRow() => _textBlock(row),
    ReceiptPairRow() => _pairBlock(row),
  };

  _Block _textBlock(ReceiptTextRow row) {
    final indent = row.indent ? _indent : 0.0;
    final width = _contentWidth - indent;
    final painter = _painter(
      row.text,
      _style(row.size, row.bold),
      align: row.centered ? TextAlign.center : _startAlign,
    )..layout(minWidth: width, maxWidth: width);
    // The indent is on the start side: the left in LTR, the right in RTL.
    final x = _margin + (_rtl ? 0 : indent);
    return _Block(painter.height, (canvas, y) {
      painter.paint(canvas, Offset(x, y));
    });
  }

  _Block _pairBlock(ReceiptPairRow row) {
    final style = _style(row.size, row.bold);
    final detail = row.kind == ReceiptPairKind.detail;
    final indent = detail ? _indent : 0.0;
    final available = _contentWidth - indent - _gap;

    // The short side takes its natural width (at most half); the other side
    // gets the rest and wraps if it must.
    final TextPainter start;
    final TextPainter end;
    if (detail) {
      start = _painter(row.start, style, align: _startAlign)
        ..layout(maxWidth: available / 2);
      final rest = available - start.width;
      end = _painter(row.end, style, align: _endAlign)
        ..layout(minWidth: rest, maxWidth: rest);
    } else {
      end = _painter(row.end, style, align: _endAlign)
        ..layout(maxWidth: available / 2);
      final rest = available - end.width;
      start = _painter(row.start, style, align: _startAlign)
        ..layout(minWidth: rest, maxWidth: rest);
    }

    final left = _margin;
    final right = widthDots - _margin;
    return _Block(math.max(start.height, end.height), (canvas, y) {
      if (_rtl) {
        start.paint(canvas, Offset(right - indent - start.width, y));
        end.paint(canvas, Offset(left, y));
      } else {
        start.paint(canvas, Offset(left + indent, y));
        end.paint(canvas, Offset(right - end.width, y));
      }
    });
  }

  TextAlign get _startAlign => _rtl ? TextAlign.right : TextAlign.left;
  TextAlign get _endAlign => _rtl ? TextAlign.left : TextAlign.right;

  /// A painter for [text] in its own direction: a value with no RTL letters
  /// (an amount like `-₪27.88`, a card number) is laid out LTR, so its minus
  /// sign and digits keep their order inside an RTL receipt.
  TextPainter _painter(
    String text,
    TextStyle style, {
    required TextAlign align,
  }) => TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: align,
    textDirection: hasRtlLetters(text) ? TextDirection.rtl : TextDirection.ltr,
  );

  static TextStyle _style(ReceiptTextSize size, bool bold) => TextStyle(
    color: const Color(0xFF000000),
    fontSize: switch (size) {
      ReceiptTextSize.small => 21,
      ReceiptTextSize.normal => 25,
      ReceiptTextSize.large => 40,
    },
    height: 1.25,
    fontWeight: bold || size == ReceiptTextSize.large
        ? FontWeight.w700
        : FontWeight.w500,
  );

  static ReceiptBitmap _pack(ByteData rgba, int width, int height) {
    final bytesPerRow = width ~/ 8;
    final bits = Uint8List(bytesPerRow * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 4;
        final luminance =
            (rgba.getUint8(i) * 299 +
                rgba.getUint8(i + 1) * 587 +
                rgba.getUint8(i + 2) * 114) ~/
            1000;
        if (luminance < _threshold) {
          bits[y * bytesPerRow + x ~/ 8] |= 0x80 >> (x % 8);
        }
      }
    }
    return ReceiptBitmap(width, height, bits);
  }
}

class _Block {
  const _Block(this.height, this.paint);

  final double height;
  final void Function(Canvas canvas, double y) paint;
}

/// The ESC/POS bytes that print [bitmap], in bands of at most [bandRows]
/// rows (printers buffer a limited image size).
List<int> escPosImage(
  ReceiptBitmap bitmap,
  EscPosImageCommand command, {
  int bandRows = 256,
}) {
  final out = <int>[];
  final bytesPerRow = bitmap.bytesPerRow;
  for (var top = 0; top < bitmap.height; top += bandRows) {
    final rows = math.min(bandRows, bitmap.height - top);
    final data = Uint8List.sublistView(
      bitmap.bits,
      top * bytesPerRow,
      (top + rows) * bytesPerRow,
    );
    switch (command) {
      case EscPosImageCommand.graphics:
        // GS ( L fn 112: store the raster in the print buffer (monochrome,
        // 1× scale); then fn 50: print it.
        final size = data.length + 10;
        out
          ..addAll([0x1D, 0x28, 0x4C, size & 0xFF, (size >> 8) & 0xFF])
          ..addAll([48, 112, 48, 1, 1, 49])
          ..addAll(_le16(bitmap.width))
          ..addAll(_le16(rows))
          ..addAll(data)
          ..addAll([0x1D, 0x28, 0x4C, 2, 0, 48, 50]);
      case EscPosImageCommand.rasterBitImage:
        // GS v 0, normal scale: the width is in bytes.
        out
          ..addAll([0x1D, 0x76, 0x30, 0])
          ..addAll(_le16(bytesPerRow))
          ..addAll(_le16(rows))
          ..addAll(data);
    }
  }
  return out;
}

List<int> _le16(int n) => [n & 0xFF, (n >> 8) & 0xFF];
