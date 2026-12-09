import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/core/mail_text.dart';

void main() {
  test('HTML reads as paragraphs, without styles or scripts', () {
    final text = htmlToText(
      '<html><head><style>p{color:red}</style><title>x</title></head>'
      '<body><p>Hello&nbsp;noor,</p><p>Line one<br>Line two</p>'
      '<script>alert(1)</script><ul><li>A</li><li>B</li></ul>'
      '<p>Tom &amp; Jerry &#8212; &#x2713;</p></body></html>',
    );
    expect(
      text,
      'Hello noor,\n\nLine one\nLine two\n\n• A\n• B\n\nTom & Jerry — ✓',
    );
  });

  test('the confirmation link is picked, not unsubscribe or privacy', () {
    final body = MailText.from(
      html: [
        '<a href="https://discord.com/privacy">Privacy</a>'
            '<a href="https://click.discord.com/ls?upn=abc">Verify Email</a>'
            '<a href="https://discord.com/unsubscribe">Unsubscribe</a>'
            '<a href="https://twitter.com/discord">Twitter</a>',
      ],
    );
    expect(body.action?.uri.host, 'click.discord.com');
    expect(body.action?.label, 'Verify Email');
    expect(body.useful.map((l) => l.uri.host), ['click.discord.com']);
  });

  test('a text-only mail has its addresses found in the text', () {
    final body = MailText.from(
      text: 'Confirm here: https://example.com/confirm?t=1. Thanks!',
    );
    expect(body.links.single.uri.toString(), 'https://example.com/confirm?t=1');
    expect(body.action, isNotNull);
  });

  test('only web links count', () {
    final body = MailText.from(
      html: ['<a href="mailto:a@b.c">mail</a><a href="javascript:x()">x</a>'],
    );
    expect(body.links, isEmpty);
  });

  test('a site is its registrable name', () {
    expect(siteOf('mail.instagram.com'), 'instagram.com');
    expect(siteOf('shop.example.co.uk'), 'example.co.uk');
    expect(siteOf('discord.com'), 'discord.com');
  });

  test('a block after a link starts its own line', () {
    expect(
      htmlToText('<a href="https://x.com/v">Verify Email</a><p>Privacy</p>'),
      'Verify Email\n\nPrivacy',
    );
  });
}
