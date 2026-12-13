import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A code field's own formatter: what the member types is what the server
/// compares (owner, 2026-12-13).
///
/// Two rules, applied to typing, pasting and autofill alike:
///
/// * **uppercase** — `hasan5` and `HASAN5` are the same code, in the field
///   before the request is ever made (the server normalises too; this is the
///   half that lets the member *see* it is right);
/// * **letters and digits only** — no spaces, no dashes, no stray characters a
///   keyboard or a paste brings along.
///
/// It caps the field at [CodeTextInputFormatter.length] as well, so a paste of
/// a sentence cannot overflow the counter.
class CodeTextInputFormatter extends TextInputFormatter {
  /// Creates a formatter for a code of [length] characters.
  CodeTextInputFormatter({required this.length});

  /// How many characters the code has.
  final int length;

  static final RegExp _valid = RegExp('[A-Z0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    final buffer = StringBuffer();
    var cursor = 0;
    for (var i = 0; i < raw.length && buffer.length < length; i++) {
      final char = raw[i].toUpperCase();
      if (!_valid.hasMatch(char)) continue;
      buffer.write(char);
      if (i < newValue.selection.end) cursor = buffer.length;
    }
    final text = buffer.toString();
    if (text == raw && newValue.selection.end <= text.length) return newValue;
    return TextEditingValue(
      text: text,
      // The caret stays where the member left it, never at the end of a paste
      // they are about to correct.
      selection: TextSelection.collapsed(offset: cursor.clamp(0, text.length)),
    );
  }
}
