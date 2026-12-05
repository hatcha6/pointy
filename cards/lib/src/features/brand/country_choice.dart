import '../../core/arabic_search.dart';
import '../../core/country_search_names.dart';

/// One country a brand is sold in, as the picker shows it.
class CountryOption {
  CountryOption({
    required this.code,
    required this.name,
    required this.flag,
    required this.available,
  });

  final String code;

  /// The shelf's Arabic name (the code when the shelf names none).
  final String name;

  /// An image reference, or empty.
  final String flag;

  /// Whether any of its cards is for sale; one with none is greyed out.
  final bool available;

  /// What it is alphabetised by: folded, without a leading «ال», so
  /// «السعودية» stands under «س» where a buyer looks for it.
  late final String sortKey = _sortKey(name);

  /// Its Arabic name, English name and code, folded once for search.
  late final String _searchText = searchText([
    name,
    code,
    countrySearchEnglish(code),
  ]);
}

String _sortKey(String name) {
  final folded = foldForSearch(name);
  // The article as written, not as folded: «ألمانيا» folds to «المانيا»
  // but is no «ال» + «مانيا».
  return name.trimLeft().startsWith('ال') && folded.length > 3
      ? folded.substring(2)
      : folded;
}

/// Up to this many countries are chips on the page; more open a picker.
const int kInlineCountryLimit = 6;

/// A picker of more than this many countries has a search field.
const int kSearchCountryLimit = 10;

/// A picker of at least this many countries is grouped under letters.
const int kLetteredCountryLimit = 20;

/// The countries most bought for, in order: what fills the quick picks
/// before the buyer has chosen any.
const List<String> kPopularCountryCodes = [
  'US',
  'SA',
  'AE',
  'TR',
  'GB',
  'DE',
  'FR',
  'EG',
  'QA',
  'KW',
];

/// [options] in alphabetical order.
List<CountryOption> sortCountries(Iterable<CountryOption> options) =>
    options.toList()..sort((a, b) => a.sortKey.compareTo(b.sortKey));

/// The letter [option] is grouped under ('#' for a name in no Arabic
/// letter, which sorts after them).
String countryLetter(CountryOption option) {
  final key = option.sortKey;
  if (key.isEmpty) {
    return '#';
  }
  final rune = key.runes.first;
  return rune >= 0x0621 && rune <= 0x064A ? String.fromCharCode(rune) : '#';
}

/// [options] grouped under their letters, in alphabetical order.
List<(String, List<CountryOption>)> letterGroups(
  Iterable<CountryOption> options,
) {
  final groups = <(String, List<CountryOption>)>[];
  final sorted = sortCountries(options);
  // A name in no Arabic letter goes last, not between «ا» and «ب».
  for (final option in [
    ...sorted.where((o) => countryLetter(o) != '#'),
    ...sorted.where((o) => countryLetter(o) == '#'),
  ]) {
    final letter = countryLetter(option);
    if (groups.isEmpty || groups.last.$1 != letter) {
      groups.add((letter, []));
    }
    groups.last.$2.add(option);
  }
  return groups;
}

/// The countries [query] finds, best first: its exact code, then names
/// that start with it, then names that hold it; alphabetical within each.
/// Arabic, English and the ISO code all find a country.
List<CountryOption> searchCountries(
  Iterable<CountryOption> options,
  String query,
) {
  final words = searchWords(query);
  if (words.isEmpty) {
    return sortCountries(options);
  }
  final exact = query.trim().toUpperCase();
  final first = words.first;
  int rank(CountryOption option) {
    if (option.code == exact) {
      return 0;
    }
    final english = foldForSearch(countrySearchEnglish(option.code));
    return option.sortKey.startsWith(first) ||
            foldForSearch(option.name).startsWith(first) ||
            english.startsWith(first) ||
            english.contains(' $first')
        ? 1
        : 2;
  }

  final found = [
    for (final option in options)
      if (matchesWords(words, option._searchText)) (rank(option), option),
  ];
  found.sort((a, b) {
    final byRank = a.$1.compareTo(b.$1);
    return byRank != 0 ? byRank : a.$2.sortKey.compareTo(b.$2.sortKey);
  });
  return [for (final (_, option) in found) option];
}

/// The few countries offered at a tap: the buyer's own recent ones first,
/// then the popular ones, then the shelf's own order; never [selected],
/// never one sold out.
List<CountryOption> quickCountries(
  List<CountryOption> options, {
  required String? selected,
  List<String> recent = const [],
  int count = 4,
}) {
  final byCode = {for (final option in options) option.code: option};
  final picked = <CountryOption>[];
  final seen = <String>{?selected};
  for (final code in [
    ...recent,
    ...kPopularCountryCodes,
    ...options.map((o) => o.code),
  ]) {
    final option = byCode[code];
    if (picked.length == count) {
      break;
    }
    if (option != null && option.available && seen.add(code)) {
      picked.add(option);
    }
  }
  return picked;
}
