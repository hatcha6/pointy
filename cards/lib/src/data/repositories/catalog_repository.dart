import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/result.dart';
import '../api/relay_api.dart';
import '../models/bundle.dart';
import '../models/catalog.dart';
import '../models/catalog_strings.dart';
import '../models/order.dart';
import 'catalog_strings_repository.dart';

/// The card shelf, kept on the device so the app opens on it at once and
/// still shows it offline. A refresh sends the stored ETag: a shelf that did
/// not change costs a 304 and no download.
///
/// The shelf comes in two parts (`GET /v2/customers/catalog`): what changes
/// often (prices, availability) with no words at all, and its words, one
/// complete pack per language ([CatalogStringsRepository]). Each is saved and
/// tagged on its own, so a price change does not send the words again, and
/// switching language sends no shelf. They meet on the way out
/// ([localizeCatalog]).
///
/// A relay from before v2 answers 404: the app then reads `GET
/// /v1/customers/catalog`, Arabic words and all, as it always did. So does it
/// when a v2 shelf has no words to go with it (none saved, none reachable):
/// a shelf of blank names is never shown.
class CatalogRepository {
  CatalogRepository({
    required this.api,
    required this.channel,
    this.preferences,
    CatalogStringsRepository? strings,
  }) : strings =
           strings ??
           CatalogStringsRepository(api: api, preferences: preferences);

  final RelayApi api;
  final String channel;
  final SharedPreferencesAsync? preferences;

  /// The shelf's words, one pack per language.
  final CatalogStringsRepository strings;

  /// The shelf as the relay sent it: a v2 shelf (no words), or a v1 one
  /// (Arabic words), as [_hasWords] marks.
  CardCatalog? _current;

  /// The v1 shelves: already in words, shown as they are.
  static final Expando<bool> _hasWords = Expando('v1 shelf');

  /// The language the shelf is shown in.
  String _language = 'ar';

  /// The words laid over a v2 shelf. While a language's pack is on its way
  /// these are still the last language's, so the shelf never goes blank.
  CatalogStrings? _strings;

  /// Each v2 shelf in [_strings]'s words, worked out once.
  Expando<CardCatalog> _localized = Expando('localized shelf');

  /// The language [useLanguage] last chose.
  String get language => _language;

  /// [raw] in words: a v1 shelf as it is, a v2 one with [_strings]; null
  /// for a v2 shelf with no words to go with it.
  CardCatalog? _shown(CardCatalog raw) {
    if (_hasWords[raw] == true) {
      return raw;
    }
    final words = _strings;
    if (words == null) {
      return null;
    }
    return _localized[raw] ??= localizeCatalog(raw, words);
  }

  void _useStrings(CatalogStrings words) {
    if (identical(words, _strings)) {
      return;
    }
    _strings = words;
    _localized = Expando('localized shelf');
  }

  /// Shows the shelf in [lang] from now on, at once with the words this
  /// device kept for it. With none kept, the words on screen stay until
  /// [refresh] brings them (Arabic ones, when there were none at all).
  Future<void> useLanguage(String lang) async {
    _language = lang;
    final saved = await strings.cached(lang);
    if (_language != lang) {
      return;
    }
    if (saved != null) {
      _useStrings(saved);
    } else if (_strings == null) {
      if (await strings.cached('ar') case final arabic?) {
        _useStrings(arabic);
      }
    }
  }

  /// The shelf as last seen, in the chosen language: what [useLanguage]
  /// changed, without asking the relay.
  CardCatalog? get current => switch (_current) {
    final shelf? => _shown(shelf) ?? _first,
    null => _first,
  };

  String get _bodyKey => 'cards.catalog.v2.$channel.body';
  String get _etagKey => 'cards.catalog.v2.$channel.etag';

  // Where a build from before v2 kept its (v1) shelf; read on the first
  // launch after the update, and in the v1 fallback.
  String get _v1BodyKey => 'cards.catalog.$channel.body';
  String get _v1EtagKey => 'cards.catalog.$channel.etag';

  /// The last shelf this device saw, or null on a first launch.
  Future<CardCatalog?> cached() async {
    if (_strings == null) {
      await useLanguage(_language);
    }
    if (_current case final shelf?) {
      return _shown(shelf);
    }
    final v2 = await _read(_bodyKey);
    if (v2 != null && _shown(v2) != null) {
      _current ??= v2;
      return _shown(_current!);
    }
    // No v2 shelf with words yet: the one an earlier build saved, in Arabic.
    final v1 = await _read(_v1BodyKey);
    if (v1 == null) {
      return null;
    }
    _hasWords[v1] = true;
    return _current ??= v1;
  }

  Future<CardCatalog?> _read(String key) async {
    final raw = await preferences?.getString(key);
    if (raw == null) {
      return null;
    }
    try {
      return await _parse(raw);
    } on Object {
      // A saved copy that cannot be read (cut short, or of another shape)
      // is no saved copy: the relay's is asked for, whole.
      return null;
    }
  }

  Future<Result<CardCatalog>>? _refreshing;

  /// The shelf as the relay has it now. Asked once at a time: callers that
  /// ask while an answer is on its way share it.
  Future<Result<CardCatalog>> refresh() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<Result<CardCatalog>> _refresh() => Result.guard(() async {
    final lang = _language;
    // The words are asked for alongside the shelf: a new shelf and its
    // words arrive together.
    final words = strings.refresh(lang);
    final shelf = await _fetch(v2: true);
    final pack = await words;
    if (shelf == null) {
      // A relay from before v2.
      return (await _fetch(v2: false))!;
    }
    if (pack != null && _language == lang) {
      _useStrings(pack);
    }
    if (_shown(shelf) case final shown?) {
      _current = shelf;
      return shown;
    }
    // A shelf with no words to show it in: the v1 shelf, in Arabic.
    return (await _fetch(v2: false))!;
  });

  /// The shelf: v2 (no words) or v1 (Arabic words). Null when the relay has
  /// no v2 shelf.
  Future<CardCatalog?> _fetch({required bool v2}) async {
    final bodyKey = v2 ? _bodyKey : _v1BodyKey;
    final etagKey = v2 ? _etagKey : _v1EtagKey;
    // Only a shelf this device holds can be answered "not modified".
    final held = _current != null && (_hasWords[_current!] == true) != v2
        ? _current
        : await _read(bodyKey);
    final etag = held == null ? null : await preferences?.getString(etagKey);
    final response = await api.getRaw(
      v2 ? '/v2/customers/catalog' : '/v1/customers/catalog',
      // This build asks for the account a top-up is sent to, so it is shown
      // those cards too.
      query: {'channel': channel, 'accounts': '1'},
      // Who is asking, when someone is signed in: the stores' review account
      // is shown the bundles even while none are on sale, so the feature
      // can be reviewed. Everyone else's shelf is the same as unsigned.
      withSession: true,
      headers: {'Accept': 'application/json', 'If-None-Match': ?etag},
    );
    if (v2 && response.statusCode == 404) {
      return null;
    }
    CardCatalog shelf;
    if (response.statusCode == 304 && held != null) {
      shelf = held;
    } else if (response.statusCode == 200) {
      shelf = await _parse(response.body);
      await _save(response, bodyKey, etagKey);
      if (v2) {
        // The v1 copy an earlier build kept is no longer read.
        await _forget(_v1BodyKey, _v1EtagKey);
      }
    } else {
      throw RelayApiException(
        status: response.statusCode,
        code: 'catalog_unavailable',
      );
    }
    if (!v2) {
      _hasWords[shelf] = true;
      _current = shelf;
    }
    return shelf;
  }

  Future<void> _save(
    http.Response response,
    String bodyKey,
    String etagKey,
  ) async {
    try {
      // The tag goes first: a copy cut short between the two is then asked
      // for again, where a new tag over an old copy would keep the old one.
      await preferences?.remove(etagKey);
      if (kIsWeb && response.body.length > _webSaveLimit) {
        // In a browser the copy lives in localStorage, a few megabytes shared
        // with the session and every other saved answer: a whole shelf filled
        // it, and each launch paid for reading it back on the one thread a
        // page has. The browser's own cache keeps the answer and asks the
        // relay "changed?" with its tag anyway.
        await preferences?.remove(bodyKey);
        return;
      }
      await preferences?.setString(bodyKey, response.body);
      if (response.headers['etag'] case final tag?) {
        await preferences?.setString(etagKey, tag);
      }
    } on Exception {
      // A full or failing disk costs the saved copy, not the shelf on screen.
    }
  }

  Future<void> _forget(String bodyKey, String etagKey) async {
    try {
      await preferences?.remove(bodyKey);
      await preferences?.remove(etagKey);
    } on Exception {
      // Left behind, it is only read again if v2 goes away.
    }
  }

  /// A whole shelf is a couple of megabytes of JSON: read on the UI thread,
  /// it froze the first frames of a low-end phone. A small one (tests, a
  /// narrow channel) is read in place, where a second isolate costs more.
  static Future<CardCatalog> _parse(String raw) async {
    if (raw.length < _parseInBackgroundFrom) {
      return _parseNow(raw);
    }
    return compute(_parseNow, raw, debugLabel: 'catalog');
  }

  static const _parseInBackgroundFrom = 64 * 1024;

  /// The largest shelf a browser keeps in localStorage (characters).
  static const _webSaveLimit = 512 * 1024;

  static CardCatalog _parseNow(String raw) =>
      CardCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  /// The first part of the shelf: what the home screen shows first, a
  /// small answer that arrives long before the whole shelf on a slow line.
  /// A v2 first part carries its own words, in the language asked. For a
  /// first launch only; it is never saved as the device's copy, which must
  /// stay the whole shelf.
  Future<Result<CardCatalog>> firstPart() => Result.guard(() async {
    final lang = _language;
    var response = await api.getRaw(
      '/v2/customers/catalog',
      query: {
        'channel': channel,
        'accounts': '1',
        'part': 'first',
        'lang': lang,
      },
      headers: {'Accept': 'application/json'},
    );
    final v2 = response.statusCode != 404;
    if (!v2) {
      response = await api.getRaw(
        '/v1/customers/catalog',
        query: {'channel': channel, 'accounts': '1', 'part': 'first'},
        headers: {'Accept': 'application/json'},
      );
    }
    if (response.statusCode != 200) {
      throw RelayApiException(
        status: response.statusCode,
        code: 'catalog_unavailable',
      );
    }
    final raw = await _parse(response.body);
    final CardCatalog part;
    if (v2) {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      part = localizeCatalog(
        raw,
        CatalogStrings(
          lang: lang,
          version: raw.version,
          strings: CatalogStrings.fromJson(json).strings,
        ),
      );
    } else {
      part = raw;
    }
    _hasWords[part] = true;
    if (!part.partial) {
      // A relay from before parts answers with the whole shelf.
      _current ??= part;
    } else {
      _first = part;
    }
    return part;
  });

  CardCatalog? _first;

  /// The shelf brands and countries are looked up in: the whole one, or
  /// its first part while the whole one is on its way.
  CardCatalog? get _known => current;

  /// A brand of the shelf this device last saw.
  CardBrand? brandOf(String key) => _known?.brand(key);

  /// A bundle of the shelf this device last saw.
  ShelfBundle? shelfBundle(String key) => _known?.shelfBundle(key);

  /// The brand an order shows: its card's, or for a bundle the bundle with
  /// the cards actually bought (their network's artwork). A bundle no longer
  /// on the shelf still shows, under its order's name with its first card's
  /// art, so a bought one never loses its picture in «كروتي».
  CardBrand? brandOfOrder(CardOrder order) {
    final bundle = bundleOfBrandKey(order.brandKey);
    if (bundle.isEmpty) {
      return brandOf(order.brandKey);
    }
    // Its cards by their items; else (items this shelf no longer has) by
    // the brands its codes carry.
    final byItem = order.bundleItems.map(_brandOfItem).nonNulls.toList();
    final cards = byItem.isNotEmpty
        ? byItem
        : [for (final code in order.codes) ?brandOf(code.brandKey)];
    if (_known?.shelfBundle(bundle) case final shelf?) {
      final pick = [
        for (final part in shelf.tiers.first.parts)
          cards
                  .map((brand) => brand.key)
                  .where((key) => part.any((card) => card.brand.key == key))
                  .firstOrNull ??
              part.first.brand.key,
      ];
      return shelf.asBrand(pick);
    }
    return CardBrand(
      key: order.brandKey,
      name: order.name.split(' · ').first,
      aliases: const [],
      category: bundleCategory,
      rank: 0,
      featured: false,
      badge: '',
      redeemHint: '',
      logo: cards.firstOrNull?.logo ?? '',
      items: const [],
    );
  }

  CardBrand? _brandOfItem(String itemKey) => cardOfItem(itemKey)?.brand;

  /// A card on the shelf by its item key, with its brand.
  ({CardBrand brand, CardItem item})? cardOfItem(String itemKey) {
    for (final brand in _known?.brands ?? const <CardBrand>[]) {
      for (final item in brand.items) {
        if (item.key == itemKey) {
          return (brand: brand, item: item);
        }
      }
    }
    return null;
  }

  /// The countries by code of [_countriesOf], the shelf they were read from.
  Map<String, CardCountry> _countries = const {};
  CardCatalog? _countriesOf;

  CardCountry? _country(String code) {
    final shelf = _known;
    if (!identical(shelf, _countriesOf)) {
      _countriesOf = shelf;
      _countries = {
        // The first of a code wins, as the shelf lists it.
        for (final country
            in (shelf?.countries ?? const <CardCountry>[]).reversed)
          country.code: country,
      };
    }
    return _countries[code];
  }

  /// A country's name as the shelf calls it (its code when unknown).
  String countryName(String code) {
    final name = _country(code)?.name ?? '';
    return name.isEmpty ? code : name;
  }

  /// A country's flag reference, or empty.
  String countryFlag(String code) => _country(code)?.flag ?? '';

  /// Where a logo or flag reference is served.
  Uri imageUrl(String reference) {
    final sum = reference.startsWith('sha256:')
        ? reference.substring(7)
        : reference;
    return api.resolve('/v1/customers/images/$sum');
  }
}
