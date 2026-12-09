import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/core/otp.dart';

void main() {
  test('finds the code people open the box for', () {
    const cases = <(String, String, String?)>[
      ('482913 هو رمز تأكيد Instagram', '', '482913'),
      ('Your Canva login code', 'Use the code 7351 to log in.', '7351'),
      ('رمز التحقق', 'رمزك هو ٤٨٢٩١٣', '482913'),
      ('Verification', 'Your code: 482 913', '482913'),
      ('Verification', 'Your code: 482-913', '482913'),
      ('Steam Guard', 'Your Steam Guard code is F7K2Q', 'F7K2Q'),
      ('Welcome', 'Thanks for joining!', null),
    ];
    for (final (subject, body, want) in cases) {
      expect(findOtp(subject, body), want, reason: '$subject / $body');
    }
  });

  test('passes over what only looks like a code', () {
    const bodies = [
      'Copyright 2026 Example Inc.',
      'Your order total is \$1299 today.',
      'Call us on +218 91 234 5678.',
      'Visit https://example.com/verify/123456 to continue.',
      'Write to help4567@example.com.',
      'The sale ends at 12:30 on 12/2026.',
    ];
    for (final body in bodies) {
      expect(findOtp('Hello', body), isNull, reason: body);
    }
  });

  test('a capitals word with no code word near it is not a code', () {
    expect(findOtp('NEW2026 SALE', 'Shop the ABC123 range now'), isNull);
  });

  test('the number beside «code» wins over another number', () {
    expect(
      findOtp(
        'Sign in',
        'Order 55551234 shipped. Your sign-in code is 908172.',
      ),
      '908172',
    );
  });

  test('the subject is read before the body', () {
    expect(findOtp('Code 111222', 'Or use 333444'), '111222');
  });
}
