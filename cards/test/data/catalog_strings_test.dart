import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pointy_cards/dev/cards_fixtures.dart';
import 'package:pointy_cards/dev/catalog_v2_fixture.dart';
import 'package:pointy_cards/src/core/result.dart';
import 'package:pointy_cards/src/data/models/catalog.dart';
import 'package:pointy_cards/src/data/models/catalog_strings.dart';
import 'package:pointy_cards/src/data/settings/app_settings.dart';
import 'package:pointy_cards/src/features/shelf/shelf_model.dart';

void main() {
  http.Response json(Object body, {String? etag}) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8', 'etag': ?etag},
  );

  final arabic = CardCatalog.fromJson(fixtureCatalog);
  final brand = arabic.brands.first;
  final item = brand.items.first;

  /// A relay that serves v2 and counts what it was asked, by path and lang.
  ({http.Client client, List<String> asked}) relay({
    bool v2 = true,
    bool packs = true,
  }) {
    final asked = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      final lang = request.url.queryParameters['lang'];
      asked.add(lang == null ? path : '$path?$lang');
      switch (path) {
        case '/v1/customers/catalog':
          return json(fixtureCatalog, etag: '"v1"');
        case '/v2/customers/catalog' when v2:
          if (request.headers['If-None-Match'] == '"shelf"') {
            return http.Response('', 304);
          }
          return json(catalogV2Of(fixtureCatalog), etag: '"shelf"');
        case '/v2/customers/catalog/strings' when v2 && packs:
          final pack = catalogPackOf(fixtureCatalog, lang!);
          final words = Map<String, String>.from(pack['strings'] as Map)
            ..[CatalogStrings.brandName(brand.key)] = switch (lang) {
              'en' => 'Name',
              'fr' => 'Nom',
              _ => brand.name,
            };
          if (request.headers['If-None-Match'] == '"$lang"') {
            return http.Response('', 304);
          }
          return json({...pack, 'strings': words}, etag: '"$lang"');
      }
      return http.Response('{"code":"not_found"}', 404);
    });
    return (client: client, asked: asked);
  }

  test('a v2 shelf and its words meet: nothing is blank', () {
    final raw = CardCatalog.fromJson(catalogV2Of(fixtureCatalog));
    expect(raw.brand(brand.key)!.name, isEmpty);
    final shown = localizeCatalog(
      raw,
      CatalogStrings.fromJson(catalogPackOf(fixtureCatalog, 'ar')),
    );
    for (final b in shown.brands) {
      final original = arabic.brand(b.key)!;
      expect(b.name, original.name);
      expect(b.items.map((i) => i.label), original.items.map((i) => i.label));
      // The Arabic name stays searchable.
      expect(b.aliases, contains(original.name));
    }
    expect(shown.brand(brand.key)!.items.first.price, item.price);
  });

  test('the shelf comes from v2, in the chosen language', () async {
    final (:client, :asked) = relay();
    final dependencies = fixtureDependencies(client: client, signedIn: false);
    final settings = AppSettings()..setLanguage('en');
    final shelf = ShelfModel(
      catalog: dependencies.catalog,
      orders: dependencies.orders,
      auth: dependencies.auth,
      settings: settings,
    );
    await shelf.load();
    expect(shelf.shelf.brand(brand.key)!.name, 'Name');
    expect(shelf.shelf.brand(brand.key)!.items.first.label, item.label);
    expect(asked, isNot(contains('/v1/customers/catalog')));

    // Another language: its words only, never the shelf again.
    asked.clear();
    settings.setLanguage('fr');
    await pumpEventQueue();
    expect(shelf.shelf.brand(brand.key)!.name, 'Nom');
    expect(asked, contains('/v2/customers/catalog/strings?fr'));
    expect(
      dependencies.catalog.brandOf(brand.key)!.name,
      'Nom',
      reason: 'orders and links read the same words',
    );

    // Back to Arabic.
    settings.setLanguage('ar');
    await pumpEventQueue();
    expect(shelf.shelf.brand(brand.key)!.name, brand.name);
    shelf.dispose();
  });

  test('a relay from before v2 is read as before, in Arabic', () async {
    final (:client, :asked) = relay(v2: false);
    final dependencies = fixtureDependencies(client: client, signedIn: false);
    await dependencies.catalog.useLanguage('en');
    final result = await dependencies.catalog.refresh();
    expect(
      (result as Ok<CardCatalog>).value.brand(brand.key)!.name,
      brand.name,
    );
    expect(asked, contains('/v1/customers/catalog'));
  });

  test('a v2 shelf with no words to show it in falls back to v1', () async {
    final (:client, :asked) = relay(packs: false);
    final dependencies = fixtureDependencies(client: client, signedIn: false);
    final result = await dependencies.catalog.refresh();
    expect(
      (result as Ok<CardCatalog>).value.brand(brand.key)!.name,
      brand.name,
    );
    expect(asked, contains('/v1/customers/catalog'));
  });

  test('the first part carries its own words', () async {
    final dependencies = fixtureDependencies(signedIn: false);
    await dependencies.catalog.useLanguage('en');
    final result = await dependencies.catalog.firstPart();
    final part = (result as Ok<CardCatalog>).value;
    expect(part.partial, isTrue);
    expect(part.brand(brand.key)!.name, brand.name);
    expect(
      part.categories.firstWhere((c) => c.key == 'telecom').name,
      'Phone credit',
    );
  });
}
