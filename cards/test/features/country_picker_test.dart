import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/src/app.dart';
import 'package:pointy_cards/src/data/models/catalog.dart';
import 'package:pointy_cards/src/dependencies.dart';
import 'package:pointy_cards/src/features/brand/brand_page.dart';
import 'package:pointy_cards/src/features/brand/country_choice.dart';
import 'package:pointy_cards/src/features/brand/country_sheet.dart';

CountryOption _option(String code, String name, {bool available = true}) =>
    CountryOption(code: code, name: name, flag: '', available: available);

final _options = [
  _option('US', 'الولايات المتحدة'),
  _option('SA', 'السعودية'),
  _option('HR', 'كرواتيا'),
  _option('AU', 'أستراليا'),
  _option('BE', 'بلجيكا'),
  _option('AE', 'الإمارات', available: false),
  _option('DE', 'ألمانيا'),
];

List<String> _codes(Iterable<CountryOption> options) => [
  for (final o in options) o.code,
];

Future<CardsDependencies> _open(
  WidgetTester tester,
  CardBrand brand, {
  CardsDependencies? dependencies,
}) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final deps = dependencies ?? fixtureDependencies();
  // The shelf names the countries.
  await tester.runAsync(deps.catalog.refresh);
  await tester.pumpWidget(
    CardsApp(
      dependencies: deps,
      home: BrandPage(brand: brand),
    ),
  );
  await tester.pumpAndSettle();
  return deps;
}

void main() {
  test('countries sort by their letter, not by «ال»', () {
    expect(_codes(sortCountries(_options)), [
      'AU', // أستراليا
      'DE', // ألمانيا: «أل» is no article
      'AE', // (ال)إمارات
      'BE', // بلجيكا
      'SA', // (ال)سعودية
      'HR', // كرواتيا
      'US', // (ال)ولايات
    ]);
    final letters = [for (final (l, _) in letterGroups(_options)) l];
    expect(letters, ['ا', 'ب', 'س', 'ك', 'و']);
  });

  test('search finds a country by its Arabic name, English name or code, '
      'the exact code first', () {
    expect(_codes(searchCountries(_options, 'كرواتيا')), ['HR']);
    expect(_codes(searchCountries(_options, 'سعوديه')), ['SA']);
    expect(_codes(searchCountries(_options, 'croatia')), ['HR']);
    expect(_codes(searchCountries(_options, 'Saudi')), ['SA']);
    expect(_codes(searchCountries(_options, 'uae')), ['AE']);
    // «us» is also in «Australia»: the country whose code it is comes first.
    expect(searchCountries(_options, 'us').first.code, 'US');
    expect(searchCountries(_options, 'zzz'), isEmpty);
  });

  test('quick picks are the recent ones, then the popular ones; never the '
      'chosen one or one sold out', () {
    final quick = quickCountries(_options, selected: 'US', recent: ['BE']);
    // BE recent; then popular US (chosen), SA, AE (sold out), TR (not sold
    // here), GB, DE; then the shelf's own order.
    expect(_codes(quick), ['BE', 'SA', 'DE', 'HR']);
  });

  testWidgets('a card in a few countries keeps them as chips on the page', (
    tester,
  ) async {
    await _open(tester, fixtureStoreBrand(countries: ['US', 'GB', 'SA']));
    expect(find.text('الدولة أو المنطقة'), findsOneWidget);
    expect(find.text('السعودية'), findsOneWidget);
    expect(find.textContaining('عرض جميع الدول'), findsNothing);
  });

  testWidgets('a card in many countries shows the chosen one, quick picks and '
      'a searchable sheet; the choice is remembered', (tester) async {
    final brand = fixtureStoreBrand(soldOut: {'IT'});
    final deps = await _open(tester, brand);
    expect(find.text('الدولة المحددة'), findsOneWidget);
    expect(find.text('الأكثر اختياراً'), findsOneWidget);
    // Only the quick picks are on the page, not all 46.
    expect(find.text('كرواتيا'), findsNothing);

    await tester.tap(find.textContaining('عرض جميع الدول'));
    await tester.pumpAndSettle();
    expect(find.byType(CountrySheet), findsOneWidget);
    expect(find.text('اختر الدولة'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'croatia');
    await tester.pumpAndSettle();
    await tester.tap(find.text('كرواتيا'));
    await tester.pumpAndSettle();
    expect(find.byType(CountrySheet), findsNothing);
    expect(
      find.descendant(
        of: find.byType(BrandPage),
        matching: find.text('كرواتيا'),
      ),
      findsOneWidget,
    );
    expect(deps.recentCountries.of(brand.key), 'HR');
    expect(deps.recentCountries.recent.first, 'HR');

    // Opened again, the page is on Croatia.
    await tester.pumpWidget(const SizedBox());
    await _open(tester, brand, dependencies: deps);
    expect(find.text('كرواتيا'), findsOneWidget);
    expect(find.text('الدولة المحددة'), findsOneWidget);
  });

  testWidgets('a country with nothing for sale cannot be chosen in the sheet', (
    tester,
  ) async {
    await _open(tester, fixtureStoreBrand(soldOut: {'HR'}));
    await tester.tap(find.textContaining('عرض جميع الدول'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'HR');
    await tester.pumpAndSettle();
    expect(find.text('غير متوفر الآن'), findsWidgets);
    await tester.tap(find.text('كرواتيا'));
    await tester.pumpAndSettle();
    expect(find.byType(CountrySheet), findsOneWidget);
  });

  testWidgets('a mid-sized list opens a sheet without a search field', (
    tester,
  ) async {
    await _open(
      tester,
      fixtureStoreBrand(
        countries: ['US', 'GB', 'SA', 'AE', 'TR', 'DE', 'FR', 'EG'],
      ),
    );
    await tester.tap(find.textContaining('عرض جميع الدول'));
    await tester.pumpAndSettle();
    expect(find.byType(CountrySheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CountrySheet),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
  });
}
