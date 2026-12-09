import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/models/temp_mail.dart';
import '../../shared/art_file_service.dart';

/// Who a mail is from, as a picture: the sender's own mark, so an inbox
/// reads at a glance (Instagram's camera, Discord's face).
///
/// The marks the app already carries come first and show at once. Other
/// sites' icons are fetched by their site name (only the name, never the
/// mail) and kept on the phone for a month. A site with no icon, or no
/// connection, gets its initial on a colour of its own.
class SenderMark extends StatelessWidget {
  const SenderMark({super.key, required this.sender, this.size = 40});

  final MailSender sender;
  final double size;

  @override
  Widget build(BuildContext context) {
    final site = sender.site;
    final fallback = _Initial(name: sender.display, size: size);
    final Widget mark = switch (_known[site]) {
      (final String asset, final Color tint) when asset.endsWith('.svg') =>
        _disc(
          SvgPicture.asset(
            asset,
            colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
          ),
        ),
      (final String asset, _) => _disc(Image.asset(asset)),
      null when fetchIcons && site.contains('.') => CachedNetworkImage(
        imageUrl: iconUrl(site),
        cacheManager: _icons,
        memCacheWidth: (size * 3).round(),
        fadeInDuration: const Duration(milliseconds: 120),
        imageBuilder: (_, image) => _disc(Image(image: image)),
        // A plain disc while it loads: the initial only when there is none.
        placeholder: (_, _) => _disc(null),
        errorWidget: (_, _, _) => fallback,
      ),
      null => fallback,
    };
    return ExcludeSemantics(child: mark);
  }

  Widget _disc(Widget? picture) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * 0.18),
    decoration: BoxDecoration(
      // Sites draw their icons for a white page, whatever the theme.
      color: Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
    ),
    child: picture,
  );

  /// Whether other sites' icons are fetched. Off on the web, where the icon
  /// service sends no CORS headers (and the web has no box anyway); widget
  /// tests turn it off too (no network, and the icon store has no disk).
  static bool fetchIcons = !kIsWeb;

  /// The icon a site shows in a browser's tab, at 128 px.
  static String iconUrl(String site) => Uri.https(
    'www.google.com',
    '/s2/favicons',
    {'domain': site, 'sz': '128'},
  ).toString();

  static final CacheManager _icons = CacheManager(
    Config(
      'cards_mail_marks',
      stalePeriod: const Duration(days: 30),
      maxNrOfCacheObjects: 300,
      fileService: ArtFileService(concurrent: 3),
    ),
  );

  /// Senders whose marks ship with the app.
  static const _known = <String, (String, Color)>{
    'instagram.com': ('assets/heard_from/instagram.svg', Color(0xFFE1306C)),
    'facebook.com': ('assets/heard_from/facebook.svg', Color(0xFF1877F2)),
    'facebookmail.com': ('assets/heard_from/facebook.svg', Color(0xFF1877F2)),
    'tiktok.com': ('assets/heard_from/tiktok.svg', Color(0xFF000000)),
    'whatsapp.com': ('assets/heard_from/whatsapp.svg', Color(0xFF25D366)),
    'steampowered.com': ('assets/brands/steam.png', Color(0xFF000000)),
    'steamcommunity.com': ('assets/brands/steam.png', Color(0xFF000000)),
    'xbox.com': ('assets/brands/xbox.png', Color(0xFF000000)),
    'ea.com': ('assets/brands/ea.png', Color(0xFF000000)),
    'rockstargames.com': ('assets/brands/rockstar.png', Color(0xFF000000)),
  };
}

/// A sender's initial on a colour picked from their name, the same each
/// time.
class _Initial extends StatelessWidget {
  const _Initial({required this.name, required this.size});

  final String name;
  final double size;

  static const _tints = [
    Color(0xFFE1306C),
    Color(0xFF5865F2),
    Color(0xFF00A3A8),
    Color(0xFFD97706),
    Color(0xFF7C3AED),
    Color(0xFF059669),
  ];

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty
        ? '@'
        : name.trim().characters.first.toUpperCase();
    final sum = name.codeUnits.fold(0, (a, b) => a + b);
    final tint = _tints[sum % _tints.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.42,
          height: 1,
        ),
      ),
    );
  }
}
