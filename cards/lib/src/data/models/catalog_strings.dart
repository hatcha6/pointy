import 'account_target.dart';
import 'bundle.dart';
import 'catalog.dart';
import 'json.dart';

/// The shelf's words in one language (`GET
/// /v2/customers/catalog/strings?lang=ar|en|fr`): a flat map from a string's
/// id to its text, laid over a v2 shelf, which has none of its own
/// ([localizeCatalog]). The relay sends every word in every language (Arabic
/// where nobody translated it), so nothing is blank.
class CatalogStrings {
  const CatalogStrings({
    required this.lang,
    required this.version,
    required this.strings,
  });

  factory CatalogStrings.fromJson(Map<String, dynamic> json) => CatalogStrings(
    lang: readString(json, 'lang'),
    version: readString(json, 'version'),
    strings: {
      for (final MapEntry(:key, :value) in readMap(json, 'strings').entries)
        if (value is String && value.trim().isNotEmpty) key: value,
    },
  );

  final String lang;
  final String version;
  final Map<String, String> strings;

  bool get isEmpty => strings.isEmpty;

  /// The text for [id], or [arabic] when there is none.
  String or(String id, String arabic) => strings[id] ?? arabic;

  // The ids, as the relay builds them (relay/internal/relay/catalog_strings.go).
  static String categoryName(String key) => 'category.name:$key';
  static String countryName(String code) => 'country.name:$code';
  static String brandName(String key) => 'brand.name:$key';
  static String brandBadge(String key) => 'brand.badge:$key';
  static String brandRedeemHint(String key) => 'brand.redeem_hint:$key';
  static String targetHint(String brand) => 'target.hint:$brand';
  static String targetLabel(String brand, String field) =>
      'target.label:$brand:$field';
  static String targetOption(String brand, String field, String value) =>
      'target.option:$brand:$field:$value';
  static String itemLabel(String brand, String item) =>
      'item.label:$brand:$item';
  static String itemPromo(String brand, String item) =>
      'item.promo:$brand:$item';
  static String bundleName(String key) => 'bundle.name:$key';
  static String bundleTagline(String key) => 'bundle.tagline:$key';
}

/// [catalog] with [strings] laid over it. A v2 shelf already keeps each
/// Arabic name among its brand's aliases, so a search typed in Arabic still
/// finds it in any language.
CardCatalog localizeCatalog(CardCatalog catalog, CatalogStrings strings) {
  if (strings.isEmpty) {
    return catalog;
  }
  return CardCatalog(
    version: catalog.version,
    channel: catalog.channel,
    testMode: catalog.testMode,
    partial: catalog.partial,
    categories: [
      for (final category in catalog.categories)
        CardCategory(
          key: category.key,
          name: strings.or(
            CatalogStrings.categoryName(category.key),
            category.name,
          ),
          rank: category.rank,
        ),
    ],
    countries: [
      for (final country in catalog.countries)
        CardCountry(
          code: country.code,
          name: strings.or(
            CatalogStrings.countryName(country.code),
            country.name,
          ),
          flag: country.flag,
        ),
    ],
    brands: [for (final brand in catalog.brands) _brand(brand, strings)],
    bundles: [
      for (final bundle in catalog.bundles)
        CardBundle(
          key: bundle.key,
          name: strings.or(CatalogStrings.bundleName(bundle.key), bundle.name),
          tagline: strings.or(
            CatalogStrings.bundleTagline(bundle.key),
            bundle.tagline,
          ),
          rank: bundle.rank,
          tiers: bundle.tiers,
          art: bundle.art,
        ),
    ],
  );
}

CardBrand _brand(CardBrand brand, CatalogStrings strings) {
  final key = brand.key;
  final name = strings.or(CatalogStrings.brandName(key), brand.name);
  return CardBrand(
    key: key,
    name: name,
    aliases: [
      ...brand.aliases,
      if (brand.name.isNotEmpty && name != brand.name) brand.name,
    ],
    category: brand.category,
    rank: brand.rank,
    featured: brand.featured,
    badge: strings.or(CatalogStrings.brandBadge(key), brand.badge),
    redeemHint: strings.or(
      CatalogStrings.brandRedeemHint(key),
      brand.redeemHint,
    ),
    redeem: brand.redeem,
    logo: brand.logo,
    webOnly: brand.webOnly,
    platform: brand.platform,
    flagCountry: brand.flagCountry,
    target: switch (brand.target) {
      final target? => _target(key, target, strings),
      null => null,
    },
    items: [
      for (final item in brand.items)
        CardItem(
          key: item.key,
          country: item.country,
          label: strings.or(
            CatalogStrings.itemLabel(key, item.key),
            item.label,
          ),
          faceValue: item.faceValue,
          faceCurrency: item.faceCurrency,
          price: item.price,
          regularPrice: item.regularPrice,
          promoBadge: strings.or(
            CatalogStrings.itemPromo(key, item.key),
            item.promoBadge,
          ),
          available: item.available,
          rank: item.rank,
        ),
    ],
  );
}

AccountTarget _target(String brand, AccountTarget target, CatalogStrings s) =>
    AccountTarget(
      kind: target.kind,
      check: target.check,
      hint: s.or(CatalogStrings.targetHint(brand), target.hint),
      fields: [
        for (final field in target.fields)
          TargetField(
            key: field.key,
            label: s.or(
              CatalogStrings.targetLabel(brand, field.key),
              field.label,
            ),
            options: [
              for (final option in field.options)
                TargetOption(
                  value: option.value,
                  label: s.or(
                    CatalogStrings.targetOption(brand, field.key, option.value),
                    option.label,
                  ),
                ),
            ],
          ),
      ],
    );
