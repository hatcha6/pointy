import 'package:flutter/services.dart';

/// A campaign code as it is typed: Latin letters in capitals, digits, `_`
/// and `-`, everything else left out (`normalizeCampaignCode`'s rule).
///
/// The cursor and the keyboard's word in progress move with the characters
/// that stay. Rewriting only the text would leave them past its end when a
/// space or an Arabic letter is dropped, and Android's keyboard refuses such
/// a value with an error.
class CampaignCodeFormatter extends TextInputFormatter {
  static final _allowed = FilteringTextInputFormatter.allow(
    RegExp('[A-Za-z0-9_-]'),
  );

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final kept = _allowed.formatEditUpdate(oldValue, newValue);
    // Only ASCII is left, and its capitals are one character each: the
    // positions above still hold.
    return kept.copyWith(text: kept.text.toUpperCase());
  }
}
