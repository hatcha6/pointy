import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/relay_api.dart';
import '../models/catalog_strings.dart';

/// The shelf's words, one complete pack per language (Arabic, English,
/// French: a word not translated is the English, then the Arabic), kept on
/// the device so a language opens at once (and offline) once it was used. A
/// refresh sends the stored ETag: an unchanged pack costs a 304.
class CatalogStringsRepository {
  CatalogStringsRepository({required this.api, this.preferences});

  final RelayApi api;
  final SharedPreferencesAsync? preferences;
  final Map<String, CatalogStrings> _packs = {};

  String _bodyKey(String lang) => 'cards.catalog_strings.$lang.body';
  String _etagKey(String lang) => 'cards.catalog_strings.$lang.etag';

  /// The pack this device last saw for [lang], or null.
  Future<CatalogStrings?> cached(String lang) async {
    if (_packs[lang] case final pack?) {
      return pack;
    }
    try {
      final raw = await preferences?.getString(_bodyKey(lang));
      if (raw == null) {
        return null;
      }
      return _packs[lang] ??= await _parse(raw);
    } on Object {
      // A saved pack that cannot be read is no saved pack.
      return null;
    }
  }

  final Map<String, Future<CatalogStrings?>> _refreshing = {};

  /// The pack as the relay has it now; the saved one when the relay cannot be
  /// reached; null when it has none (a relay from before v2).
  Future<CatalogStrings?> refresh(String lang) =>
      _refreshing[lang] ??= _refresh(lang).whenComplete(() {
        // A block: `remove` returns this very future, which whenComplete
        // would then wait on, forever.
        _refreshing.remove(lang);
      });

  Future<CatalogStrings?> _refresh(String lang) async {
    final saved = await cached(lang);
    final etag = saved == null
        ? null
        : await preferences?.getString(_etagKey(lang));
    try {
      final response = await api.getRaw(
        '/v2/customers/catalog/strings',
        query: {'lang': lang},
        headers: {'Accept': 'application/json', 'If-None-Match': ?etag},
      );
      if (response.statusCode == 304 && saved != null) {
        return saved;
      }
      if (response.statusCode == 404 || response.statusCode == 400) {
        // A relay from before v2 (or a language it no longer offers): the
        // app reads the v1 shelf, in Arabic.
        await _forget(lang);
        return null;
      }
      if (response.statusCode != 200) {
        return saved;
      }
      final pack = await _parse(response.body);
      _packs[lang] = pack;
      try {
        await preferences?.remove(_etagKey(lang));
        if (kIsWeb && response.body.length > _webSaveLimit) {
          // In a browser the copy would live in localStorage, shared with the
          // session and the shelf; the browser's own cache keeps the answer
          // and asks the relay "changed?" with its tag anyway (as the shelf).
          await preferences?.remove(_bodyKey(lang));
          return pack;
        }
        await preferences?.setString(_bodyKey(lang), response.body);
        if (response.headers['etag'] case final tag?) {
          await preferences?.setString(_etagKey(lang), tag);
        }
      } on Exception {
        // A full disk costs the saved copy, not the words on screen.
      }
      return pack;
    } on Object {
      return saved;
    }
  }

  Future<void> _forget(String lang) async {
    _packs.remove(lang);
    try {
      await preferences?.remove(_bodyKey(lang));
      await preferences?.remove(_etagKey(lang));
    } on Object {
      // Nothing to keep anyway.
    }
  }

  /// A whole pack is every word of the shelf: read on the UI thread at
  /// launch, a large one costs the first frames, as the shelf did. A small
  /// one is read in place, where a second isolate costs more.
  static Future<CatalogStrings> _parse(String raw) async {
    if (raw.length < _parseInBackgroundFrom) {
      return _parseNow(raw);
    }
    return compute(_parseNow, raw, debugLabel: 'catalog strings');
  }

  static const _parseInBackgroundFrom = 64 * 1024;

  /// The largest pack a browser keeps in localStorage (characters).
  static const _webSaveLimit = 256 * 1024;

  static CatalogStrings _parseNow(String raw) =>
      CatalogStrings.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  @visibleForTesting
  void clearMemory() => _packs.clear();
}
