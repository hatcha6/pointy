/// A mail's body as the app shows it: plain text that reads well, and the
/// links it carries, with the one that confirms the address picked out.
///
/// Mails come as text, HTML, or both. HTML is turned into text here (no web
/// view: a throwaway box has no business running a sender's scripts or
/// loading its trackers), keeping paragraphs and the links' addresses.
class MailText {
  const MailText({required this.text, required this.links});

  /// Builds the readable body from what the mail service sent: its [text]
  /// when it has one, else its [html] turned into text. Links come from the
  /// HTML's anchors when there is HTML, else from the text.
  factory MailText.from({String text = '', List<String> html = const []}) {
    final markup = html.join('\n');
    final links = <MailBodyLink>[];
    final seen = <String>{};
    void add(String href, String label) {
      final uri = Uri.tryParse(href.trim());
      if (uri == null ||
          !(uri.scheme == 'https' || uri.scheme == 'http') ||
          uri.host.isEmpty ||
          !seen.add(uri.toString())) {
        return;
      }
      links.add(MailBodyLink(uri: uri, label: _collapse(label)));
    }

    if (markup.trim().isNotEmpty) {
      for (final m in _anchor.allMatches(markup)) {
        add(_decode(m.group(1) ?? m.group(2) ?? ''), _strip(m.group(3) ?? ''));
      }
    }
    final body = text.trim().isNotEmpty ? text : htmlToText(markup);
    if (links.isEmpty) {
      for (final m in _url.allMatches(body)) {
        add(m.group(0)!.replaceAll(RegExp(r'[).,;:!?»"]+$'), ''), '');
      }
    }
    return MailText(text: _tidy(body), links: links);
  }

  final String text;
  final List<MailBodyLink> links;

  /// The link that confirms the address or signs in, if the mail has one:
  /// what most of these mails exist for. Unsubscribe and privacy links never
  /// count.
  MailBodyLink? get action {
    MailBodyLink? best;
    var bestScore = 0;
    for (final link in useful) {
      final words = '${link.label} ${link.uri.path} ${link.uri.query}'
          .toLowerCase();
      var score = 0;
      for (final (pattern, weight) in _actionWords) {
        if (pattern.hasMatch(words)) {
          score += weight;
        }
      }
      if (score > bestScore) {
        best = link;
        bestScore = score;
      }
    }
    return best;
  }

  /// The links worth listing: not unsubscribing, not the sender's legal
  /// pages, not social profiles, at most six.
  List<MailBodyLink> get useful => [
    for (final link in links)
      if (!_noise.hasMatch('${link.label} ${link.uri}')) link,
  ].take(6).toList();

  static final _actionWords = [
    (RegExp(r'verif|confirm|activat|validate'), 10),
    (RegExp(r'تأكيد|تفعيل|تحقق|تحقّق'), 10),
    (RegExp(r'sign.?in|log.?in|magic|token|auth'), 6),
    (RegExp(r'تسجيل الدخول|الدخول'), 6),
    (RegExp(r'reset|password|كلمة'), 5),
    (RegExp(r'get started|continue|متابعة|ابدأ'), 2),
  ];

  static final _noise = RegExp(
    r'unsubscribe|إلغاء الاشتراك|privacy|terms|policy|preferences|'
    r'facebook\.com/|twitter\.com/|x\.com/|instagram\.com/|linkedin\.com/|'
    r'youtube\.com/|help center|support|mailto:',
    caseSensitive: false,
  );
}

/// One link in a mail: where it goes, and the words it was written on.
class MailBodyLink {
  const MailBodyLink({required this.uri, this.label = ''});

  final Uri uri;
  final String label;

  /// The site, as people know it: `discord.com`, never `click.discord.com`.
  String get site => siteOf(uri.host);
}

/// The registrable part of [host]: `mail.instagram.com` → `instagram.com`,
/// `shop.example.co.uk` → `example.co.uk`.
String siteOf(String host) {
  final labels = host.toLowerCase().split('.').where((l) => l.isNotEmpty);
  final parts = labels.toList();
  if (parts.length <= 2) {
    return parts.join('.');
  }
  final secondLevel = parts[parts.length - 2];
  final keep = _secondLevels.contains(secondLevel) ? 3 : 2;
  return parts.sublist(parts.length - keep).join('.');
}

const _secondLevels = {'co', 'com', 'net', 'org', 'gov', 'edu', 'ac', 'ne'};

/// [html] as plain text: blocks on their own lines, scripts and styles gone,
/// entities decoded.
String htmlToText(String html) {
  if (html.trim().isEmpty) {
    return '';
  }
  var out = html
      .replaceAll(_hidden, ' ')
      .replaceAll(_comment, ' ')
      .replaceAll(_lineBreak, '\n')
      .replaceAll(_blockEnd, '\n\n')
      .replaceAll(_blockStart, '\n\n')
      .replaceAll(_listItem, '\n• ');
  out = _strip(out);
  return _tidy(out);
}

String _strip(String html) => _decode(html.replaceAll(_tag, ''));

String _collapse(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Whitespace as a reader wants it: no runs of spaces, at most one blank
/// line, nothing at either end.
String _tidy(String text) {
  final lines = [
    for (final line in text.replaceAll('\r\n', '\n').split('\n'))
      line.replaceAll(RegExp(r'[ \t ‌]+'), ' ').trim(),
  ];
  final out = <String>[];
  for (final line in lines) {
    if (line.isEmpty && (out.isEmpty || out.last.isEmpty)) {
      continue;
    }
    out.add(line);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}

String _decode(String text) => text.replaceAllMapped(_entity, (m) {
  final name = m.group(1)!;
  if (name.startsWith('#x') || name.startsWith('#X')) {
    final code = int.tryParse(name.substring(2), radix: 16);
    return code == null ? m.group(0)! : String.fromCharCode(code);
  }
  if (name.startsWith('#')) {
    final code = int.tryParse(name.substring(1));
    return code == null ? m.group(0)! : String.fromCharCode(code);
  }
  return _entities[name.toLowerCase()] ?? m.group(0)!;
});

const _entities = {
  'nbsp': ' ',
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'zwnj': '',
  'zwj': '',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
  'mdash': '—',
  'ndash': '–',
  'hellip': '…',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'middot': '·',
  'bull': '•',
};

final _hidden = RegExp(
  r'<(head|style|script|title|noscript)[^>]*>[\s\S]*?</\1\s*>',
  caseSensitive: false,
);
final _comment = RegExp(r'<!--[\s\S]*?-->');
final _lineBreak = RegExp(r'<br\s*/?>', caseSensitive: false);
final _blockEnd = RegExp(
  r'</(p|div|tr|table|h[1-6]|blockquote|section|center|ul|ol)\s*>',
  caseSensitive: false,
);
// A block opened straight after a link or a line of text starts a new line
// too ("Verify Email" then "Privacy" ran together as "Verify EmailPrivacy").
final _blockStart = RegExp(
  r'<(p|div|tr|table|h[1-6]|blockquote|section|center|ul|ol)(\s[^>]*)?>',
  caseSensitive: false,
);
final _listItem = RegExp(r'<li[^>]*>', caseSensitive: false);
final _tag = RegExp(r'<[^>]+>');
final _entity = RegExp(r'&(#[xX]?[0-9a-fA-F]+|[a-zA-Z]+);');
final _anchor = RegExp(
  r'''<a\b[^>]*?href\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>([\s\S]*?)</a\s*>''',
  caseSensitive: false,
);
final _url = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);
