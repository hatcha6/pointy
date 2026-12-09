import '../../dependencies.dart';
import 'events.dart';

/// Tells analytics the language the app is shown in: on every event (`lang`),
/// so any funnel can be broken down by it, and as an event of its own when
/// the customer switches. A language set by a web link (`?lang=`) before
/// analytics started is the language from the first event, not a switch.
void followLanguage(CardsDependencies dependencies) {
  final settings = dependencies.settings;
  final analytics = dependencies.analytics;
  var shown = settings.locale.languageCode;
  analytics.describe('lang', shown);
  settings.addListener(() {
    final now = settings.locale.languageCode;
    if (now == shown) {
      return;
    }
    analytics
      ..languageChanged(from: shown, to: now)
      ..describe('lang', now);
    shown = now;
  });
}
