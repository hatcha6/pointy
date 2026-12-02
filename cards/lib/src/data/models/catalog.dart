import '../../core/money.dart';
import 'account_target.dart';
import 'bundle.dart';
import 'json.dart';

/// The card shelf as the relay shows this app build (`GET
/// /v1/customers/catalog`): retail prices only, narrowed to what the channel
/// may sell.
class CardCatalog {
  const CardCatalog({
    required this.version,
    required this.channel,
    required this.testMode,
    required this.categories,
    required this.countries,
    required this.brands,
    this.bundles = const [],
    this.partial = false,
  });

  factory CardCatalog.fromJson(Map<String, dynamic> json) => CardCatalog(
    version: readString(json, 'version'),
    partial: readBool(json, 'partial'),
    channel: readString(json, 'channel'),
    testMode: readBool(json, 'test_mode'),
    categories: [
      for (final c in readList(json, 'categories')) CardCategory.fromJson(c),
    ],
    countries: [
      for (final c in readList(json, 'countries')) CardCountry.fromJson(c),
    ],
    brands: [
      for (final b in readList(json, 'brands'))
        // A card sent to an account this build cannot ask for is left off,
        // never sold without its account.
        if (b['target'] == null ||
            AccountTarget.fromJson(readMap(b, 'target')) != null)
          CardBrand.fromJson(b),
    ],
    bundles: [
      for (final b in readList(json, 'bundles')) CardBundle.fromJson(b),
    ],
  );

  static const empty = CardCatalog(
    version: '',
    channel: '',
    testMode: false,
    categories: [],
    countries: [],
    brands: [],
  );

  final String version;
  final String channel;
  final bool testMode;
  final List<CardCategory> categories;
  final List<CardCountry> countries;
  final List<CardBrand> brands;

  /// Cards sold together for less, as the relay defines them; [shelfBundles]
  /// are the ones this shelf can sell. None until the relay serves them:
  /// that is the switch that turns bundles on.
  final List<CardBundle> bundles;

  static final Expando<List<ShelfBundle>> _shelfBundles = Expando();

  /// The bundles whose every part is on this shelf, by rank.
  List<ShelfBundle> get shelfBundles => _shelfBundles[this] ??= [
    for (final bundle in [...bundles]..sort((a, b) => a.rank - b.rank))
      ?ShelfBundle.resolve(bundle, this),
  ];

  ShelfBundle? shelfBundle(String key) =>
      shelfBundles.where((bundle) => bundle.key == key).firstOrNull;

  /// Only the first part of the shelf (what the home screen shows first),
  /// shown on a first launch while the whole shelf is still arriving.
  final bool partial;

  /// A brand, or a bundle's stand-in brand ("bundle:…") with its default
  /// pick.
  CardBrand? brand(String key) {
    for (final brand in brands) {
      if (brand.key == key) {
        return brand;
      }
    }
    final bundle = bundleOfBrandKey(key);
    return bundle.isEmpty ? null : shelfBundle(bundle)?.asBrand();
  }
}

class CardCategory {
  const CardCategory({
    required this.key,
    required this.name,
    required this.rank,
  });

  factory CardCategory.fromJson(Map<String, dynamic> json) => CardCategory(
    key: readString(json, 'key'),
    name: readString(json, 'name'),
    rank: readInt(json, 'rank'),
  );

  final String key;
  final String name;
  final int rank;
}

class CardCountry {
  const CardCountry({
    required this.code,
    required this.name,
    required this.flag,
  });

  factory CardCountry.fromJson(Map<String, dynamic> json) => CardCountry(
    code: readString(json, 'code'),
    name: readString(json, 'name'),
    flag: readString(json, 'flag'),
  );

  final String code;
  final String name;

  /// An image reference ("sha256:…") served by `/v1/customers/images/`.
  final String flag;
}

class CardBrand {
  const CardBrand({
    required this.key,
    required this.name,
    required this.aliases,
    required this.category,
    required this.rank,
    required this.featured,
    required this.badge,
    required this.redeemHint,
    this.redeem,
    required this.logo,
    required this.items,
    this.webOnly = false,
    this.platform = '',
    this.target,
    this.flagCountry = '',
  });

  factory CardBrand.fromJson(Map<String, dynamic> json) => CardBrand(
    key: readString(json, 'key'),
    name: readString(json, 'name'),
    aliases: [
      for (final alias in (json['aliases'] as List? ?? const []))
        if (alias is String) alias,
    ],
    category: readString(json, 'category'),
    rank: readInt(json, 'rank'),
    featured: readBool(json, 'featured'),
    badge: readString(json, 'badge'),
    redeemHint: readString(json, 'redeem_hint'),
    redeem: CardRedeem.fromJson(json['redeem']),
    logo: readString(json, 'logo'),
    items: [for (final i in readList(json, 'items')) CardItem.fromJson(i)],
    webOnly: readBool(json, 'web_only'),
    platform: readString(json, 'platform'),
    target: json['target'] is Map<String, dynamic>
        ? AccountTarget.fromJson(json['target'] as Map<String, dynamic>)
        : null,
  );

  /// An eSIM's destination (ISO code; empty for a region): its card is drawn
  /// with this flag. Never comes from the catalog.
  final String flagCountry;

  /// A bundle's stand-in ([ShelfBundle.asBrand]).
  bool get isBundle => category == bundleCategory;

  final String key;
  final String name;
  final List<String> aliases;
  final String category;
  final int rank;
  final bool featured;
  final String badge;
  final String redeemHint;

  /// What the app does with a bought code; null where only the hint is known.
  final CardRedeem? redeem;

  /// The card art reference, or empty when the brand has none.
  final String logo;
  final List<CardItem> items;

  /// Shown in this build but bought on the website only: the App Store
  /// build may not sell gift cards (guideline 3.1.1), so it lists them with
  /// their prices and no way to pay.
  final bool webOnly;

  /// The store a game is played on ("steam", "xbox", "ea", "rockstar");
  /// empty for every other card.
  final String platform;

  /// The store a game key (or a Steam gift) is played on, which its tile
  /// names; null for every other card, and for a store this build has no
  /// badge for.
  GamePlatform? get gamePlatform => GamePlatform.parse(platform);

  /// What the buyer types for a card sent straight to an account (a game's
  /// player ID, a Telegram username); null for a card that is a code.
  final AccountTarget? target;

  /// Credit sent to an account, bought one at a time, with no code.
  bool get toAccount => target != null;

  bool get anyAvailable => items.any((item) => item.available);

  /// The currencies its cards come in, where that is what tells them apart:
  /// a card sold in no one country, in dollars and in euros. Its page then
  /// shows one currency at a time, as it shows one country at a time for a
  /// card sold per country. Empty for every other card.
  List<String> get currencies {
    if (items.any(
      (item) => item.country.isNotEmpty || item.faceCurrency.isEmpty,
    )) {
      return const [];
    }
    final seen = <String>{};
    final all = [
      for (final item in items)
        if (seen.add(item.faceCurrency)) item.faceCurrency,
    ];
    return all.length < 2 ? const [] : all;
  }

  /// The first card for sale (the first card, when none is): its country
  /// and currency are the ones the page opens on, so it never opens on a
  /// store or a currency where everything is sold out.
  CardItem? get _openingItem =>
      items.where((item) => item.available).firstOrNull ?? items.firstOrNull;

  /// The country its page opens on ('' for a card sold in no one country).
  String get openingCountry => _openingItem?.country ?? '';

  /// The currency its page opens on; null when [currencies] is empty.
  String? get openingCurrency =>
      currencies.isEmpty ? null : _openingItem?.faceCurrency;

  /// The cheapest price among the sellable cards (all, when none is). Sold
  /// per country or region, the one its page opens on: a cheaper price in a
  /// store the buyer cannot use says nothing.
  Money? get fromPrice {
    final first = openingCountry;
    final currency = openingCurrency;
    final shown = items
        .where(
          (item) =>
              item.country == first &&
              (currency == null || item.faceCurrency == currency),
        )
        .toList();
    final available = shown.where((item) => item.available).toList();
    return (available.isEmpty ? shown : available)
        .map((item) => item.price)
        .fold<Money?>(
          null,
          (min, price) => min == null || price.compareTo(min) < 0 ? price : min,
        );
  }
}

class CardItem {
  const CardItem({
    required this.key,
    required this.country,
    required this.label,
    required this.faceValue,
    required this.faceCurrency,
    required this.price,
    required this.regularPrice,
    required this.promoBadge,
    required this.available,
    required this.rank,
  });

  factory CardItem.fromJson(Map<String, dynamic> json) {
    final promo = readMap(json, 'promo');
    return CardItem(
      key: readString(json, 'key'),
      country: readString(json, 'country'),
      label: readString(json, 'label'),
      faceValue: readString(json, 'face_value'),
      faceCurrency: readString(json, 'face_currency'),
      price: Money.parse(readString(json, 'price')),
      regularPrice: Money.parse(readString(json, 'regular_price')),
      promoBadge: readString(promo, 'badge'),
      available: readBool(json, 'available'),
      rank: readInt(json, 'rank'),
    );
  }

  final String key;
  final String country;
  final String label;
  final String faceValue;
  final String faceCurrency;

  /// What the customer pays for one.
  final Money price;
  final Money regularPrice;
  final String promoBadge;
  final bool available;
  final int rank;

  bool get onPromo => regularPrice > price;
}

extension on Money {
  bool operator >(Money other) => compareTo(other) > 0;
}

/// The stores the relay names a game's platform by, each with its mark.
enum GamePlatform {
  steam('assets/brands/steam.png'),
  xbox('assets/brands/xbox.png'),
  ea('assets/brands/ea.png'),
  rockstar('assets/brands/rockstar.png');

  const GamePlatform(this.mark);

  /// The store's own logo, in its colours.
  final String mark;

  static GamePlatform? parse(String raw) =>
      values.where((p) => p.name == raw.trim()).firstOrNull;
}

/// How a brand's code is redeemed from the phone: what it dials, or the
/// issuer's page (`core/redeem.dart` turns it into a step for one code).
class CardRedeem {
  const CardRedeem({
    required this.kind,
    required this.template,
    this.byCountry = const {},
    this.pattern,
  });

  /// Null for anything that is not a usable redeem: one wrong entry in the
  /// catalog costs a button, not the shelf.
  static CardRedeem? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final kind = readString(json, 'kind');
    final template = readString(json, 'template');
    if (kind.isEmpty || template.isEmpty) {
      return null;
    }
    RegExp? pattern;
    final source = readString(json, 'pattern');
    if (source.isNotEmpty) {
      try {
        pattern = RegExp('^(?:$source)\$');
      } on FormatException {
        return null;
      }
    }
    return CardRedeem(
      kind: kind,
      template: template,
      byCountry: {
        for (final MapEntry(:key, :value) in readMap(
          json,
          'by_country',
        ).entries)
          if (value is String) key: value,
      },
      pattern: pattern,
    );
  }

  /// Stands for the code in a template.
  static const String placeholder = '{code}';

  final String kind;
  final String template;
  final Map<String, String> byCountry;
  final RegExp? pattern;
}
