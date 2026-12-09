import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/links/link_inbox.dart';
import '../analytics/analytics.dart';
import '../analytics/events.dart';
import 'firebase_options.dart';

/// Notifications: the company's messages (an offer, a new card on the
/// shelf), written in Firebase's console and sent to topics every phone
/// joins: `all`, and its build's channel (`ios`, `play`, `apk`). The App
/// Store build sells services only, so an offer on game cards goes to `play`
/// and `apk`, never `all`.
///
/// A message whose data carries `link` (a `https://cards.dftr.ly/…` address)
/// opens that place when tapped, as the link itself would; `campaign` names
/// the message in analytics.
///
/// The relay also tells a customer how an order ended that they walked away
/// from (a card a supplier delivered minutes late, or one refunded): `order`
/// names it, and `link` opens it in «كروتي».
///
/// The phone's own question is asked once, after the customer's first card
/// is revealed: by then a notification is worth something to them. The
/// account page has the switch.
class Push extends ChangeNotifier {
  Push();

  /// The app's messenger, for the pages' own notes along the bottom.
  final GlobalKey<ScaffoldMessengerState> messenger = GlobalKey();

  /// A message that arrived while the app is open, shown by the app itself
  /// along the top ([InAppNotices]); null when none is up.
  final ValueNotifier<PushNotice?> notice = ValueNotifier(null);

  final Map<String, List<bool Function()>> _showing = {};

  /// A page showing [order] says so while it is up: the order's own message
  /// then stays quiet, since the page already has what it says. [onScreen]
  /// answers whether the page is the one in front right now. The returned
  /// call stops.
  VoidCallback watch(String order, bool Function() onScreen) {
    _showing.putIfAbsent(order, () => []).add(onScreen);
    return () {
      final pages = _showing[order];
      pages?.remove(onScreen);
      if (pages != null && pages.isEmpty) {
        _showing.remove(order);
      }
    };
  }

  /// Whether a page in front is showing [order].
  bool showing(String order) =>
      order.isNotEmpty &&
      (_showing[order]?.any((onScreen) => onScreen()) ?? false);

  /// Puts up a message that arrived while the app is open, unless it is
  /// about an order already on screen.
  void arrived(PushNotice message) {
    if (showing(message.order)) {
      return;
    }
    notice.value = message;
  }

  /// Whether this build has notifications at all (not the web, not tests).
  bool get available => false;

  /// The customer's switch is on and the phone lets the app notify.
  bool get enabled => false;

  /// Starts listening: taps open their links in [links]. Asks nothing.
  Future<void> start(LinkInbox links) async {}

  /// Asks the phone, the first time only.
  Future<void> offer() async {}

  /// The customer's switch; false when the phone still will not allow it.
  Future<bool> setEnabled(bool on) async => false;

  /// This device's notification token, for the relay to reach this customer
  /// here; null where there is none (yet).
  Future<String?> deviceToken() async => null;

  /// A new token, when Firebase replaces this device's.
  Stream<String> get tokenChanges => const Stream.empty();

  /// The app's language: the company's messages come in it. An Arabic phone
  /// joins no language topic, as every build before this one.
  Future<void> useLanguage(String language) async {}
}

/// A message to show inside the app.
class PushNotice {
  const PushNotice({
    required this.title,
    required this.body,
    this.order = '',
    this.onOpen,
    this.actionLabel = '',
    this.onAction,
  });

  final String title;
  final String body;

  /// A button of its own beside the message («نسخ» on a mail's code),
  /// shown when [onAction] is set; the banner leaves once it is pressed.
  final String actionLabel;
  final VoidCallback? onAction;

  /// The order it is about, if any.
  final String order;

  /// Opens what it is about; null when it opens nothing.
  final VoidCallback? onOpen;
}

/// No notifications: the web build, tests and the preview harness.
class NoPush extends Push {}

/// Firebase Cloud Messaging, on the phone apps.
class FirebasePush extends Push {
  FirebasePush({
    required this.options,
    required this.channel,
    required this.analytics,
    this.preferences,
  });

  /// The phone apps' Firebase project, else nothing.
  static Push forPlatform({
    required String channel,
    required Analytics analytics,
    SharedPreferencesAsync? preferences,
  }) {
    final options = cardsFirebaseOptions();
    return options == null
        ? NoPush()
        : FirebasePush(
            options: options,
            channel: channel,
            analytics: analytics,
            preferences: preferences,
          );
  }

  final FirebaseOptions options;
  final String channel;
  final Analytics analytics;
  final SharedPreferencesAsync? preferences;

  static const _onKey = 'push.on';
  static const _askedKey = 'push.asked';

  LinkInbox? _links;
  final _ready = Completer<bool>();
  bool _on = true;
  bool _allowed = false;

  /// A phone app has notifications from the start; a Firebase that will not
  /// start leaves the switch unable to turn on.
  @override
  bool get available => true;

  @override
  bool get enabled => _on && _allowed;

  List<String> get _topics => ['all', channel];

  /// The languages with a topic of their own (the relay's
  /// customerLanguageTopic); Arabic has none.
  static const _languageTopics = ['en', 'fr'];
  String _language = 'ar';

  @override
  Future<void> useLanguage(String language) async {
    if (language == _language) {
      return;
    }
    _language = language;
    if (await _ready.future && enabled) {
      await _joinLanguage();
    }
  }

  /// Joins this language's topic and leaves the others'.
  Future<void> _joinLanguage() async {
    final messaging = FirebaseMessaging.instance;
    try {
      if (!await _apnsReady()) {
        return;
      }
      for (final language in _languageTopics) {
        if (language == _language) {
          await messaging.subscribeToTopic('lang-$language');
        } else {
          await messaging.unsubscribeFromTopic('lang-$language');
        }
      }
    } catch (error) {
      debugPrint('Notifications: language topic not joined: $error');
    }
  }

  @override
  Future<void> start(LinkInbox links) async {
    _links = links;
    try {
      await Firebase.initializeApp(options: options);
      _on = await preferences?.getBool(_onKey) ?? true;
      final messaging = FirebaseMessaging.instance;
      // A message that arrives while the app is open is the app's to show:
      // it knows when the customer is already looking at what it says.
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );
      FirebaseMessaging.onMessageOpenedApp.listen(_opened);
      FirebaseMessaging.onMessage.listen(_arrived);
      final first = await messaging.getInitialMessage();
      if (first != null) {
        _opened(first);
      }
      _allowed = _allows(await messaging.getNotificationSettings());
      _ready.complete(true);
      notifyListeners();
      if (enabled) {
        unawaited(_join());
      }
    } catch (error) {
      // Notifications never stand in the customer's way.
      debugPrint('Notifications did not start: $error');
      if (!_ready.isCompleted) {
        _ready.complete(false);
      }
    }
  }

  @override
  Future<String?> deviceToken() async {
    if (!await _ready.future || !enabled) {
      return null;
    }
    try {
      if (!await _apnsReady()) {
        return null;
      }
      // The registration token FCM's HTTP v1 API sends to. Its successor,
      // register(), answers with an installation id instead, which the
      // relay's sender does not address.
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (error) {
      debugPrint('Notifications: no token: $error');
      return null;
    }
  }

  @override
  // Only once Firebase has started: before that, touching
  // FirebaseMessaging.instance throws, and at launch that stops the app on
  // its splash. See deviceToken for the deprecated call.
  Stream<String> get tokenChanges =>
      Stream.fromFuture(_ready.future).asyncExpand(
        (started) => started
            // ignore: deprecated_member_use
            ? FirebaseMessaging.instance.onTokenRefresh
            : const Stream<String>.empty(),
      );

  @override
  Future<void> offer() async {
    if (!await _ready.future ||
        _allowed ||
        await preferences?.getBool(_askedKey) == true) {
      return;
    }
    await _ask();
  }

  @override
  Future<bool> setEnabled(bool on) async {
    if (!await _ready.future) {
      return false;
    }
    _on = on;
    notifyListeners();
    await preferences?.setBool(_onKey, on);
    if (!on) {
      unawaited(_leave());
      return true;
    }
    return _allowed || await _ask();
  }

  Future<bool> _ask() async {
    await preferences?.setBool(_askedKey, true);
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      _allowed = _allows(settings);
      analytics.pushPermission(granted: _allowed);
      notifyListeners();
      if (enabled) {
        unawaited(_join());
      }
    } catch (error) {
      debugPrint('Notifications: $error');
    }
    return _allowed;
  }

  static bool _allows(NotificationSettings settings) =>
      settings.authorizationStatus == AuthorizationStatus.authorized ||
      settings.authorizationStatus == AuthorizationStatus.provisional;

  /// Joins the topics.
  Future<void> _join() async {
    final messaging = FirebaseMessaging.instance;
    try {
      if (!await _apnsReady()) {
        return;
      }
      for (final topic in _topics) {
        await messaging.subscribeToTopic(topic);
      }
    } catch (error) {
      debugPrint('Notifications: topics not joined: $error');
    }
    await _joinLanguage();
  }

  /// An iPhone's APNs token, which Firebase needs first and which can come
  /// a moment after the permission does. Always ready elsewhere.
  Future<bool> _apnsReady() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return true;
    }
    for (var tries = 0; tries < 10; tries++) {
      if (await FirebaseMessaging.instance.getAPNSToken() != null) {
        return true;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  Future<void> _leave() async {
    try {
      for (final topic in [
        ..._topics,
        for (final language in _languageTopics) 'lang-$language',
      ]) {
        await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
      }
    } catch (error) {
      debugPrint('Notifications: topics not left: $error');
    }
  }

  void _opened(RemoteMessage message) {
    final link = Uri.tryParse(message.data['link']?.toString() ?? '');
    analytics.pushOpened(
      link: link?.toString() ?? '',
      campaign: message.data['campaign']?.toString() ?? '',
    );
    if (link != null && link.hasAbsolutePath) {
      _links?.open(link);
    }
  }

  /// A message while the app is open, on either phone: the app shows it.
  void _arrived(RemoteMessage message) {
    final notification = message.notification;
    if (notification == null) {
      return;
    }
    final link = Uri.tryParse(message.data['link']?.toString() ?? '');
    arrived(
      PushNotice(
        title: notification.title ?? '',
        body: notification.body ?? '',
        order: message.data['order']?.toString() ?? '',
        onOpen: link == null || !link.hasAbsolutePath
            ? null
            : () => _opened(message),
      ),
    );
  }
}
