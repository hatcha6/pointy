import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The countries this phone's buyer chose cards for: the last of each brand
/// (its page opens on it next time) and the last few of any brand (offered
/// first among the quick picks).
class RecentCountries {
  RecentCountries({this.preferences});

  /// Null in tests and the preview: the choices are kept in memory.
  final SharedPreferencesAsync? preferences;

  static const _recentKey = 'cards.recent_countries';
  static const _brandKey = 'cards.brand_countries';

  /// How many recent countries are kept.
  static const keep = 6;

  /// How many brands keep their own last country.
  static const keepBrands = 60;

  List<String> _recent = const [];
  Map<String, String> _byBrand = const {};

  /// Most recent first.
  List<String> get recent => _recent;

  /// The country last chosen on [brand]'s page, if any.
  String? of(String brand) => _byBrand[brand];

  Future<void> load() async {
    final preferences = this.preferences;
    if (preferences == null) {
      return;
    }
    try {
      _recent = (await preferences.getStringList(_recentKey)) ?? const [];
      final raw = await preferences.getString(_brandKey);
      if (raw != null) {
        _byBrand = (jsonDecode(raw) as Map<String, dynamic>).map(
          (brand, code) => MapEntry(brand, '$code'),
        );
      }
    } on Object {
      // Unreadable choices are forgotten; the pages open as the shelf says.
    }
  }

  /// Forgets every choice: the customer signed out.
  Future<void> clear() async {
    _recent = const [];
    _byBrand = const {};
    await preferences?.remove(_recentKey);
    await preferences?.remove(_brandKey);
  }

  /// [code] was chosen on [brand]'s page.
  void remember(String brand, String code) {
    if (code.isEmpty) {
      return;
    }
    _recent = [code, ..._recent.where((c) => c != code)].take(keep).toList();
    // The brand chosen last goes to the end, so the oldest go first.
    final byBrand = Map.of(_byBrand)
      ..remove(brand)
      ..[brand] = code;
    while (byBrand.length > keepBrands) {
      byBrand.remove(byBrand.keys.first);
    }
    _byBrand = byBrand;
    final preferences = this.preferences;
    if (preferences == null) {
      return;
    }
    // A choice that cannot be written still holds for this session.
    preferences.setStringList(_recentKey, _recent).catchError((Object _) {});
    preferences
        .setString(_brandKey, jsonEncode(_byBrand))
        .catchError((Object _) {});
  }
}
