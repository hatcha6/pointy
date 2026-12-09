// Dev-only (previews and tests; safe to delete): a v1 fixture shelf split
// the way the relay splits it for v2 (relay/internal/relay/
// customer_catalog_v2.go, catalog_strings.go): the shelf with no words, and
// one complete pack of words per language.

import '../src/data/models/catalog_strings.dart';

/// A few English and French words for previews; the rest stays Arabic, as the
/// relay serves a word nobody translated.
const Map<String, Map<String, String>> fixtureTranslations = {
  'en': {
    'category.name:telecom': 'Phone credit',
    'category.name:gaming': 'Games',
    'category.name:gift_cards': 'Gift cards',
  },
  'fr': {
    'category.name:telecom': 'Crédit téléphonique',
    'category.name:gaming': 'Jeux',
    'category.name:gift_cards': 'Cartes cadeaux',
  },
};

/// [shelf] (a v1 answer) with its words left out.
Map<String, dynamic> catalogV2Of(Map<String, dynamic> shelf) {
  Map<String, dynamic> without(Map<String, dynamic> json, List<String> keys) =>
      {
        for (final entry in json.entries)
          if (!keys.contains(entry.key)) entry.key: entry.value,
      };
  return {
    ...without(shelf, ['categories', 'countries', 'brands', 'bundles']),
    'version': 'v2-${shelf['version']}',
    'categories': [
      for (final c in _list(shelf['categories'])) without(c, ['name']),
    ],
    'countries': [
      for (final c in _list(shelf['countries'])) without(c, ['name']),
    ],
    'brands': [
      for (final b in _list(shelf['brands']))
        {
          ...without(b, ['name', 'badge', 'redeem_hint', 'items', 'target']),
          'aliases': [...?(b['aliases'] as List?), b['name']],
          if (b['target'] is Map<String, dynamic>)
            'target': _targetWithoutWords(b['target'] as Map<String, dynamic>),
          'items': [
            for (final i in _list(b['items'])) without(i, ['label']),
          ],
        },
    ],
    'bundles': [
      for (final b in _list(shelf['bundles'])) without(b, ['name', 'tagline']),
    ],
  };
}

/// Every word of [shelf] in [lang]: its Arabic, with [fixtureTranslations]
/// over it (French over English).
Map<String, dynamic> catalogPackOf(Map<String, dynamic> shelf, String lang) {
  final words = <String, String>{};
  void add(String id, Object? text) {
    if (text is String && text.trim().isNotEmpty) {
      words[id] = text;
    }
  }

  for (final c in _list(shelf['categories'])) {
    add(CatalogStrings.categoryName('${c['key']}'), c['name']);
  }
  for (final c in _list(shelf['countries'])) {
    add(CatalogStrings.countryName('${c['code']}'), c['name']);
  }
  for (final b in _list(shelf['brands'])) {
    final key = '${b['key']}';
    add(CatalogStrings.brandName(key), b['name']);
    add(CatalogStrings.brandBadge(key), b['badge']);
    add(CatalogStrings.brandRedeemHint(key), b['redeem_hint']);
    if (b['target'] case final Map<String, dynamic> target) {
      add(CatalogStrings.targetHint(key), target['hint']);
      for (final f in _list(target['fields'])) {
        add(CatalogStrings.targetLabel(key, '${f['key']}'), f['label']);
        for (final o in _list(f['options'])) {
          add(
            CatalogStrings.targetOption(key, '${f['key']}', '${o['value']}'),
            o['label'],
          );
        }
      }
    }
    for (final i in _list(b['items'])) {
      add(CatalogStrings.itemLabel(key, '${i['key']}'), i['label']);
    }
  }
  for (final b in _list(shelf['bundles'])) {
    add(CatalogStrings.bundleName('${b['key']}'), b['name']);
    add(CatalogStrings.bundleTagline('${b['key']}'), b['tagline']);
  }
  for (final layer in switch (lang) {
    'en' => ['en'],
    'fr' => ['en', 'fr'],
    _ => const <String>[],
  }) {
    for (final MapEntry(:key, :value)
        in (fixtureTranslations[layer] ?? const {}).entries) {
      if (words.containsKey(key)) {
        words[key] = value;
      }
    }
  }
  return {'lang': lang, 'version': '$lang-${words.length}', 'strings': words};
}

Map<String, dynamic> _targetWithoutWords(Map<String, dynamic> target) => {
  for (final entry in target.entries)
    if (entry.key != 'hint' && entry.key != 'fields') entry.key: entry.value,
  'fields': [
    for (final f in _list(target['fields']))
      {
        for (final entry in f.entries)
          if (entry.key != 'label' && entry.key != 'options')
            entry.key: entry.value,
        if (f['options'] is List)
          'options': [
            for (final o in _list(f['options'])) {'value': o['value']},
          ],
      },
  ],
};

List<Map<String, dynamic>> _list(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>().toList() : const [];
