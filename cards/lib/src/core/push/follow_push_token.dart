import 'dart:async';

import 'package:flutter/widgets.dart';

import '../result.dart';
import '../../dependencies.dart';

/// Keeps the relay told where this device takes notifications while a
/// customer is signed in: the token once they sign in with notifications on,
/// a new one when Firebase replaces it, nothing ("") once they turn them off.
/// That is how the company's console reaches one customer's phones. The
/// call carries the app's language, so the relay writes this phone's
/// notifications in it: a new language is told the same way, and the phone
/// joins that language's topic for the company's messages.
void followPushToken(CardsDependencies dependencies) {
  final push = dependencies.push;
  if (!push.available) {
    return;
  }
  final session = dependencies.auth.session;
  final settings = dependencies.settings;
  // What the relay was last told, for which session, in which language.
  String? toldSession;
  String? told;
  String? toldLanguage;
  var running = false;
  var again = false;

  Future<void> sync() async {
    if (running) {
      again = true;
      return;
    }
    running = true;
    try {
      do {
        again = false;
        final current = session.value?.sessionId;
        if (current == null) {
          toldSession = told = null;
          continue;
        }
        final token = push.enabled ? await push.deviceToken() ?? '' : '';
        final language = settings.locale.languageCode;
        if (current == toldSession &&
            token == told &&
            language == toldLanguage) {
          continue;
        }
        final result = await dependencies.auth.registerPushToken(token);
        if (result is Ok && session.value?.sessionId == current) {
          toldSession = current;
          told = token;
          toldLanguage = language;
        }
      } while (again);
    } finally {
      running = false;
    }
  }

  void languageChanged() {
    unawaited(push.useLanguage(settings.locale.languageCode));
    sync();
  }

  session.addListener(sync);
  push.addListener(sync);
  settings.addListener(languageChanged);
  unawaited(push.useLanguage(settings.locale.languageCode));
  // A token the relay could not be told (no connection) is told on the next
  // return to the app, not only at the next sign-in or token change: else
  // the customer's "card ready" notifications never reach this phone. Once
  // told, a resume costs nothing (the same token for the same session).
  AppLifecycleListener(onResume: sync);
  push.tokenChanges.listen((_) {
    // Firebase replaced it: tell the relay the new one.
    told = null;
    sync();
  });
  sync();
}
