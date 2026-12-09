import 'package:flutter/widgets.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/push/push.dart';
import '../../data/models/temp_mail.dart';
import '../../shared/cards_scope.dart';
import '../links/cards_link.dart';
import 'mail_row.dart';

/// A mail that came into «بريد مؤقت» while the customer is elsewhere in the
/// app: the in-app banner drops in with the sender and, when the mail
/// carries one, its code and a «نسخ» button, so the code is copied without
/// leaving the page they are on. Tapped, it opens the mail.
///
/// Nothing is shown while the box's own page is in front: it shows the mail
/// itself. Outside the app nothing is shown at all: the phone suspends the
/// box's live feed in the background, and the relay never holds the box
/// (mail.tm's terms forbid a proxy, and its limit is per address), so there
/// is no notification to send. What came meanwhile is there on return.
void announceMail(BuildContext context, MailSummary mail) {
  final scope = CardsScope.of(context);
  if (scope.tempMail.onScreen?.call() ?? false) {
    return;
  }
  final l10n = AppLocalizations.of(context);
  final code = mail.code;
  scope.push.arrived(
    PushNotice(
      title: mail.from.display,
      body: code == null
          ? (mail.subject.isEmpty ? l10n.tempMailNoSubject : mail.subject)
          : l10n.tempMailCodePill('\u2066$code\u2069'),
      onOpen: () =>
          scope.links.deliver(MailLink(message: mail.id, source: 'notice')),
      actionLabel: code == null ? '' : l10n.copyAction,
      onAction: code == null
          ? null
          : () {
              if (context.mounted) {
                copyMailCode(context, code, from: 'notice');
              }
            },
    ),
  );
}
