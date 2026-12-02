import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/src/shared/glass_button.dart';

void main() {
  setUp(() => GlassButton.debugNativeGlass = true);
  tearDown(() => GlassButton.debugNativeGlass = null);

  testWidgets('the native glass steps out while a sheet covers its page, '
      'and comes back after', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                GlassButton(
                  symbol: 'square.and.arrow.up',
                  icon: const Icon(Icons.ios_share_rounded),
                  tooltip: 'share',
                  onPressed: (_) {},
                ),
                TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const SizedBox(height: 300),
                  ),
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CNButton), findsOneWidget);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Our own glass, the same size: no native view under the backdrop.
    expect(find.byType(CNButton), findsNothing);
    expect(find.byTooltip('share'), findsOneWidget);
    expect(tester.getSize(find.byType(IconButton)), const Size(44, 44));

    Navigator.of(tester.element(find.text('open'))).pop();
    await tester.pumpAndSettle();
    // The sheet is gone, but its backdrop has only just faded: our glass
    // stays a moment longer, or the dark bar flashes as the sheet closes.
    expect(find.byType(CNButton), findsNothing);
    // Step by a frame until the native button is back.
    var waited = Duration.zero;
    while (find.byType(CNButton).evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 16));
      waited += const Duration(milliseconds: 16);
      expect(waited, lessThanOrEqualTo(GlassButton.settle));
    }
    // It comes up over our glass, which stays until the native view has
    // had time to show: the button never blinks out.
    expect(find.byType(IconButton), findsOneWidget);
    final native = tester.element(find.byType(CNButton));
    await tester.pump(GlassButton.handover);
    expect(find.byType(IconButton), findsNothing);
    // The very same native button: a rebuilt one is a new iOS view, which
    // blinks out for a few frames.
    expect(tester.element(find.byType(CNButton)), same(native));
  });

  testWidgets('a sheet opened again before the native glass is back keeps '
      'our glass', (tester) async {
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              page = context;
              return GlassButton(
                symbol: 'xmark',
                icon: const Icon(Icons.close_rounded),
                tooltip: 'close',
                onPressed: (_) {},
              );
            },
          ),
        ),
      ),
    );
    void open() => showModalBottomSheet<void>(
      context: page,
      builder: (_) => const SizedBox(height: 300),
    );
    open();
    await tester.pumpAndSettle();
    Navigator.of(page).pop();
    await tester.pumpAndSettle();
    open();
    await tester.pumpAndSettle();
    await tester.pump(GlassButton.settle);
    expect(find.byType(CNButton), findsNothing);
    Navigator.of(page).pop();
    await tester.pumpAndSettle();
    await tester.pump(GlassButton.settle);
    expect(find.byType(CNButton), findsOneWidget);
    await tester.pump(GlassButton.handover);
  });
}
