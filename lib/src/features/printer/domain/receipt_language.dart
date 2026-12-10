import 'package:flutter/painting.dart';

/// The language receipts are printed in — the kiosk's `printer_config.language`
/// (set in the dashboard's Printer tab, or for a session in the kiosk's printer
/// settings). Independent of the shopper's UI language: a store prints one
/// language for its records.
enum ReceiptLanguage {
  english('en', 'English', TextDirection.ltr),
  hebrew('he', 'עברית', TextDirection.rtl);

  const ReceiptLanguage(this.code, this.nativeName, this.direction);

  /// The backend's id of the language (ISO 639-1).
  final String code;

  /// The language's name in itself, for the language picker.
  final String nativeName;

  final TextDirection direction;

  /// Printed as a raster image rather than printer text. The printer's text
  /// mode is latin1 only, so Hebrew is drawn by Flutter's text engine — which
  /// also lays out right-to-left text mixed with numbers correctly — and sent
  /// as an ESC/POS raster bitmap.
  bool get printsAsImage => this != english;

  /// The language with [code]; [english] for a missing or unknown one.
  static ReceiptLanguage fromCode(String? code) {
    for (final language in values) {
      if (language.code == code) return language;
    }
    return english;
  }
}

/// Whether [text] holds a Hebrew or Arabic letter — text to lay out
/// right-to-left. Anything else (an amount like `-₪27.88`, a card number, a
/// Latin brand) is laid out left-to-right, even inside a Hebrew receipt, so
/// its minus sign and digits keep their order.
bool hasRtlLetters(String text) => text.runes.any(
  (r) =>
      (r >= 0x0590 && r <= 0x08FF) ||
      (r >= 0xFB1D && r <= 0xFDFF) ||
      (r >= 0xFE70 && r <= 0xFEFF),
);
