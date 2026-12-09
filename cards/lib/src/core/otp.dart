/// Finds the one-time code a message carries: what people open a throwaway
/// mailbox for, so the app lifts it out of the text and puts a copy button
/// beside it.
///
/// A code is 4 to 8 digits (`482913`, `482 913`, `482-913`), or 5 to 8
/// capital letters and digits mixed (`F7K2Q`, Steam's style). Numbers that
/// only look like codes are passed over: years, prices, times, phone numbers,
/// and anything inside a web or mail address. When a message holds several,
/// the one nearest a word like «رمز», "code" or "OTP" wins, and the subject is
/// read before the body.
String? findOtp(String subject, [String body = '']) {
  for (final text in [subject, body]) {
    final found = _best(text);
    if (found != null) {
      return found;
    }
  }
  return null;
}

String? _best(String raw) {
  if (raw.isEmpty) {
    return null;
  }
  final text = _normalize(raw);
  final blocked = [
    for (final m in _addresses.allMatches(text)) (m.start, m.end),
  ];
  bool inside(int at) => blocked.any((b) => at >= b.$1 && at < b.$2);

  final keywords = [for (final m in _keyword.allMatches(text)) m.start];
  _Candidate? best;
  void consider(String code, int start, int end, {required bool mixed}) {
    if (inside(start) || _looksLikeSomethingElse(text, code, start, end)) {
      return;
    }
    final near = keywords.isEmpty
        ? null
        : keywords
              .map((k) => (k - start).abs())
              .reduce((a, b) => a < b ? a : b);
    // A mixed code with no keyword near it is too likely to be a word in
    // capitals (a product, an order reference): only numbers stand alone.
    if (mixed && (near == null || near > 60)) {
      return;
    }
    final score = (near ?? 1000) + (code.length == 6 ? 0 : 5);
    if (best == null || score < best!.score) {
      best = _Candidate(code, score);
    }
  }

  for (final m in _digits.allMatches(text)) {
    final code = m.group(0)!.replaceAll(RegExp(r'[ \-]'), '');
    if (code.length >= 4 && code.length <= 8) {
      consider(code, m.start, m.end, mixed: false);
    }
  }
  for (final m in _mixed.allMatches(text)) {
    final code = m.group(0)!;
    if (RegExp(r'\d').hasMatch(code) && RegExp(r'[A-Z]').hasMatch(code)) {
      consider(code, m.start, m.end, mixed: true);
    }
  }
  return best?.code;
}

class _Candidate {
  const _Candidate(this.code, this.score);

  final String code;
  final int score;
}

/// Arabic-Indic and Persian digits read as Western ones, so «٤٨٢٩١٣» is a
/// code too.
String _normalize(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      out.writeCharCode(0x30 + rune - 0x0660);
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      out.writeCharCode(0x30 + rune - 0x06F0);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// Digits, optionally split once or twice by a space or a hyphen
/// (`482 913`, `12-34-56`), standing on their own.
final _digits = RegExp(
  r'(?<![\w.,:/#+$€£-])(?:\d{4,8}|\d{2,4}(?:[ \-]\d{2,4}){1,2})'
  r'(?![\w%]|[.,:]\d)',
);

/// Capitals and digits mixed, standing on their own.
final _mixed = RegExp(r'(?<![\w-])[A-Z0-9]{5,8}(?![\w-])');

/// Words that sit next to a code, in the languages these messages come in.
final _keyword = RegExp(
  r'code|otp|pin\b|passcode|verification|verify|confirm|one[- ]time|'
  r'security|login|sign[- ]in|رمز|كود|الرمز|التحقق|التفعيل|تأكيد|'
  r'código|codigo|kod|code de|vérification|verifizierung|bestätigung',
  caseSensitive: false,
);

/// Web and mail addresses: a number inside one is never the code.
final _addresses = RegExp(
  r'https?://\S+|www\.\S+|[\w.+-]+@[\w-]+\.[\w.-]+',
  caseSensitive: false,
);

bool _looksLikeSomethingElse(String text, String code, int start, int end) {
  // A year, standing alone or in a date.
  if (code.length == 4) {
    final value = int.parse(code.replaceAll(RegExp(r'\D'), '').padLeft(4, '0'));
    if (value >= 1900 && value <= 2099) {
      return true;
    }
  }
  final before = text.substring((start - 12).clamp(0, start), start);
  final after = text.substring(end, (end + 12).clamp(end, text.length));
  // A price or an amount.
  if (RegExp(
        r'(\$|€|£|usd|eur|lyd|د\.ل|دينار|dollar)\s*$',
        caseSensitive: false,
      ).hasMatch(before) ||
      RegExp(
        r'^\s*(\$|€|£|usd|eur|lyd|د\.ل|دينار|dollars?)',
        caseSensitive: false,
      ).hasMatch(after)) {
    return true;
  }
  // A phone number: a leading plus or a long run of groups.
  if (before.endsWith('+') || RegExp(r'\+\d*\s*$').hasMatch(before)) {
    return true;
  }
  // A time of day or a date written with slashes.
  if (RegExp(r'^[:/]\d').hasMatch(after) ||
      RegExp(r'\d[:/]$').hasMatch(before)) {
    return true;
  }
  return false;
}
