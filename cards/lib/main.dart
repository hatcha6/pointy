import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'src/app.dart';
import 'src/shared/esim_card_art.dart';
import 'src/config.dart';
import 'src/core/analytics/follow_customer.dart';
import 'src/core/analytics/follow_language.dart';
import 'src/core/push/follow_push_token.dart';
import 'src/dependencies.dart';
import 'src/features/splash/splash_overlay.dart';
import 'src/shared/art_preloader.dart';

/// Held for the app's life: a launch that could not read the session reads
/// it again when the customer brings the app forward.
// ignore: unused_element
AppLifecycleListener? _resumed;

Future<void> main() async {
  // cards.dftr.ly/brand/pubg, not /#/brand/pubg: the web build answers to
  // the same addresses that open the app on a phone.
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  registerFlagLicense();
  ArtPreloader.prepareMemory();
  final dependencies = CardsDependencies.live(CardsConfig.fromEnvironment());
  // The system's splash covers all of it; none waits on another.
  // The customer's language and theme are known before the first frame.
  // So is the art it opens on, under the same splash.
  // Analytics starts right after the settings (a customer who turned sharing
  // off sends nothing, not even the app opening), beside the rest rather than
  // after all of it: its native setup was the launch's last wait.
  final (_, _, _, opening, _) = await (
    dependencies.settings
        .load()
        .then((_) => _languageOfTheLink(dependencies))
        .then(
          (_) => dependencies.analytics.start(
            share: dependencies.settings.shareUsage,
          ),
        ),
    dependencies.auth.restore(),
    dependencies.attribution.load(),
    _opening(),
    dependencies.art?.prepareFirstScreen() ?? Future<void>.value(),
  ).wait;
  // Read long before a brand page needs it: not worth a wait at launch.
  unawaited(dependencies.recentCountries.load());
  // A campaign code an earlier run could not hand over goes now.
  unawaited(dependencies.attribution.flush());
  followCustomer(dependencies);
  followLanguage(dependencies);
  dependencies.frames.start();
  // Not waited on: a tapped notification's link waits in the inbox.
  unawaited(dependencies.push.start(dependencies.links));
  followPushToken(dependencies);
  _resumed = AppLifecycleListener(
    onResume: () => unawaited(dependencies.auth.restoreIfMissing()),
  );
  runApp(CardsApp(dependencies: dependencies, splash: opening));
}

/// A page of the site opened in English or French (cards.dftr.ly/…?lang=en,
/// the address a search engine lists it under) opens the app in that
/// language, as the visitor's own choice.
void _languageOfTheLink(CardsDependencies dependencies) {
  if (!kIsWeb) {
    return;
  }
  final language = Uri.base.queryParameters['lang'];
  if (language != null) {
    dependencies.settings.setLanguage(language);
  }
}

/// The opening to play, with its pictures decoded. None on the web: the
/// page's own splash has stood through the whole download already, so the
/// app shows itself the moment it can, and the opening's pictures are
/// never fetched.
Future<SplashOpening?> _opening() async {
  if (kIsWeb) {
    return null;
  }
  final (run, art) = await (SplashMemory.next(), SplashArt.load()).wait;
  return SplashOpening(run, art: art);
}
