import 'package:flutter/services.dart';

/// A phone number's field: only [allowed] characters, at most [maxLength].
///
/// What the keyboard sends is kept as it is while it already fits, so typing
/// and the keyboard's own composing are untouched. Anything that has to be
/// cut (a pasted sentence, an autofilled number with dashes, a keyboard
/// composing a word) comes back as the text alone, with the cursor at its end
/// and nothing in composition. Flutter's own filter-then-limit pair kept the
/// keyboard's ranges from the longer text, and Android's keyboard then threw
/// "invalid selection start" at sign-in (PostHog, 2026-11-28).
class PhoneInputFormatter extends TextInputFormatter {
  PhoneInputFormatter({required this.allowed, this.maxLength = 16});

  final RegExp allowed;
  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final kept = StringBuffer();
    for (final char in newValue.text.characters) {
      if (kept.length >= maxLength) {
        break;
      }
      if (allowed.hasMatch(char)) {
        kept.write(char);
      }
    }
    final text = kept.toString();
    if (text == newValue.text) {
      return newValue;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

extension on String {
  /// One entry per UTF-16 code unit pair is enough here: every allowed
  /// character is a single code unit, so a surrogate pair is never kept.
  Iterable<String> get characters => runes.map(String.fromCharCode);
}
