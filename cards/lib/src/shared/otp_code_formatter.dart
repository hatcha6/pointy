import 'package:flutter/services.dart';

/// The code in [raw], at most [length] Western digits: whatever reached the
/// field, however it got there.
///
/// - Arabic-Indic (٠-٩), Persian (۰-۹) and full-width digits count, so a
///   phone with an Arabic number pad can type the code.
/// - A whole message pasted in («رمز الدخول 123456، صالح 5 دقائق») gives
///   the one run of exactly [length] digits in it.
/// - A whole code arriving on top of what was there (the system's autofill
///   after two digits were typed, or a code sent in twice) replaces it: the
///   last [length] digits are the code that just came.
/// - Typing past the end changes nothing: the first [length] stay.
///
/// [before] is what the field held, so a code arriving can be told from
/// digits typed one at a time.
String otpDigits(String raw, int length, {String before = ''}) {
  final text = _westernDigits(raw);
  final runs = RegExp(r'\d+').allMatches(text).map((m) => m[0]!).toList();
  final digits = runs.join();
  if (digits.length <= length) {
    return digits;
  }
  if (runs.length > 1) {
    final whole = runs.where((run) => run.length == length);
    if (whole.isNotEmpty) {
      return whole.last;
    }
  }
  final arrived = digits.length - _westernDigits(before).length;
  if (arrived >= length) {
    return digits.substring(digits.length - length);
  }
  return digits.substring(0, length);
}

String _westernDigits(String text) {
  final out = StringBuffer();
  for (final unit in text.runes) {
    out.writeCharCode(switch (unit) {
      >= 0x0660 && <= 0x0669 => unit - 0x0660 + 0x30, // ٠-٩
      >= 0x06F0 && <= 0x06F9 => unit - 0x06F0 + 0x30, // ۰-۹
      >= 0xFF10 && <= 0xFF19 => unit - 0xFF10 + 0x30, // ０-９
      _ => unit,
    });
  }
  return out.toString();
}

/// The field of a one-time code: [otpDigits] of whatever is typed, pasted
/// or filled in, with the cursor after the last digit and no word left in
/// composition, so the keyboard is never handed a range past the text.
class OtpCodeFormatter extends TextInputFormatter {
  OtpCodeFormatter(this.length);

  final int length;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final code = otpDigits(newValue.text, length, before: oldValue.text);
    return TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
  }
}
