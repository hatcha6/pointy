import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/features/shell/web_warm_up.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  static int created = 0;

  @override
  void initState() {
    super.initState();
    created++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Future<void> _pumpWarmUp(WidgetTester tester) async {
  WebWarmUp.debugNeeded = true;
  _CounterState.created = 0;
  await tester.pumpWidget(
    const Directionality(
      textDirection: TextDirection.rtl,
      child: WebWarmUp(child: _Counter()),
    ),
  );
}

void main() {
  tearDown(() => WebWarmUp.debugNeeded = null);

  testWidgets('off the web it is its child, untouched', (tester) async {
    await tester.pumpWidget(const WebWarmUp(child: _Counter()));
    await tester.pump(const Duration(seconds: 10));
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(Stack), findsNothing);
  });

  testWidgets('the effects are drawn in the first two frames, under the '
      'splash, and the app under them keeps its place', (tester) async {
    await _pumpWarmUp(tester);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.byType(Opacity), findsOneWidget);
    await tester.pump();
    expect(find.byType(Opacity), findsOneWidget);
    await tester.pump();
    expect(find.byType(Opacity), findsNothing);
    // Never taken out of the tree and put back: that rebuilds all of it.
    expect(_CounterState.created, 1);
  });

  testWidgets('the text styles follow one at a time, each for one frame, '
      'only while the screen is still', (tester) async {
    await _pumpWarmUp(tester);
    await tester.pump();
    await tester.pump();

    var drawn = 0;
    for (var i = 0; i < 40 && drawn < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      if (find.byType(Text).evaluate().isNotEmpty) {
        drawn++;
        await tester.pump();
        expect(find.byType(Text), findsNothing, reason: 'one frame only');
      }
    }
    expect(drawn, 4);
    expect(_CounterState.created, 1);

    // Done: nothing more however long it stays.
    await tester.pump(const Duration(seconds: 10));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('a finger on the screen holds the text styles back', (
    tester,
  ) async {
    await _pumpWarmUp(tester);
    await tester.pump();
    await tester.pump();
    final finger = await tester.startGesture(const Offset(100, 100));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Text), findsNothing);
    }
    await finger.up();
    var drawn = false;
    for (var i = 0; i < 10 && !drawn; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      drawn = find.byType(Text).evaluate().isNotEmpty;
    }
    expect(drawn, isTrue);
    await tester.pump(const Duration(seconds: 30));
  });
}
