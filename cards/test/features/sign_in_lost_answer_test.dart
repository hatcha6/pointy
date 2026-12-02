import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/app.dart';
import 'package:pointy_cards/src/features/sign_in/sign_in_sheet.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// The fixture relay, whose sign-in routes are played by [otp] and
/// [verify]; every verify sent is kept in [verifies].
http.Client _relay({
  required http.Response Function() otp,
  required http.Response Function(int attempt) verify,
  List<Map<String, dynamic>>? verifies,
}) {
  final fixture = fixtureRelay();
  return MockClient((request) async {
    switch (request.url.path) {
      case '/v1/customers/auth/otp':
        return otp();
      case '/v1/customers/auth/verify':
        verifies?.add(jsonDecode(request.body) as Map<String, dynamic>);
        return verify(verifies?.length ?? 1);
    }
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes;
    return fixture.send(copy).then(http.Response.fromStream);
  });
}

final _signedIn = {
  'access_token': 'pca1.a',
  'refresh_token': 'pcr1.r',
  'session_id': 'session-1',
  'customer': {'id': 'customer-1', 'phone': '218912345678'},
  'created': false,
};

Future<void> _open(WidgetTester tester, http.Client client) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    CardsApp(
      dependencies: fixtureDependencies(
        signedIn: false,
        client: client,
        // The sheet's own handling, not the waits between retries.
        retryDelays: const [],
      ),
      home: const Scaffold(body: SignInSheet()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a code already on its way (its answer lost) opens the code '
      'boxes, not an error', (tester) async {
    await _open(
      tester,
      _relay(
        otp: () => _json({
          'code': 'too_soon',
          'retry_at': DateTime.now()
              .add(const Duration(seconds: 25))
              .toUtc()
              .toIso8601String(),
        }, 429),
        verify: (_) => _json(_signedIn),
      ),
    );
    await tester.enterText(find.byType(TextField), '091 234 5678');
    await tester.tap(find.text('أرسل الرمز'));
    await tester.pumpAndSettle();

    expect(find.text('أدخل الرمز'), findsOneWidget);
    expect(find.textContaining('091 234 5678'), findsOneWidget);
    // Discard the resend countdown's timer.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a lost answer to the code keeps it typed, and the next tap '
      'sends the same code', (tester) async {
    final verifies = <Map<String, dynamic>>[];
    await _open(
      tester,
      _relay(
        otp: () => _json({
          'phone': '218912345678',
          'phone_masked': '091•••678',
          'code_length': 6,
        }),
        verify: (attempt) => attempt == 1
            ? throw http.ClientException('Connection closed')
            : _json(_signedIn),
        verifies: verifies,
      ),
    );
    await tester.enterText(find.byType(TextField), '091 234 5678');
    await tester.tap(find.text('أرسل الرمز'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.pumpAndSettle();

    expect(verifies, hasLength(1));
    expect(
      find.text('تعذّر الاتصال. تحقّق من الإنترنت وحاول مجدداً.'),
      findsOneWidget,
    );
    final field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.controller?.text, '123456');

    // The customer taps on: the same code goes again.
    await tester.tap(find.widgetWithText(FilledButton, 'متابعة'));
    await tester.pumpAndSettle();
    expect(verifies, hasLength(2));
    expect(verifies.last['code'], '123456');
    expect(verifies.last['device'], verifies.first['device']);
    await tester.pumpWidget(const SizedBox());
  });
}
