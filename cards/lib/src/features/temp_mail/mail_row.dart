import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/analytics.dart';
import '../../core/analytics/events.dart';
import '../../data/models/temp_mail.dart';
import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/haptics.dart';
import '../../shared/pill.dart';
import 'mail_art.dart';
import 'sender_mark.dart';

/// One mail in the inbox: who, what, when, and its code ready to copy
/// without opening it.
class MailRow extends StatelessWidget {
  const MailRow({
    super.key,
    required this.message,
    required this.read,
    required this.onTap,
  });

  final MailSummary message;
  final bool read;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final code = message.code;
    final muted = theme.colorScheme.onSurfaceVariant;
    final subject = message.subject.isEmpty
        ? l10n.tempMailNoSubject
        : message.subject;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(CardsSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SenderMark(sender: message.from),
            const SizedBox(width: CardsSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          message.from.display,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: read
                                ? FontWeight.w600
                                : FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        mailAgo(
                          context,
                          message.receivedAt,
                          CardsScope.of(context).tempMail.now(),
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                        ),
                      ),
                      if (!read) ...[
                        const SizedBox(width: CardsSpace.sm),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Sensitive(
                    child: Text(
                      subject,
                      textDirection: mailDirection(subject),
                      textAlign: pageSide(context),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                  if (code != null) ...[
                    const SizedBox(height: CardsSpace.sm),
                    _CodePill(code: code),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row's code: tapped, it is copied, with no need to open the mail.
class _CodePill extends StatelessWidget {
  const _CodePill({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: '${l10n.tempMailCopyCode} $code',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => copyMailCode(context, code, from: 'row'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Sensitive(
            child: Pill(
              text: l10n.tempMailCodePill('\u2066$code\u2069'),
              tone: PillTone.success,
              icon: Icons.copy_rounded,
            ),
          ),
        ),
      ),
    );
  }
}

/// Copies a mail's [code] and says so along the bottom; [from] tells
/// analytics where (row, message, notice).
Future<void> copyMailCode(
  BuildContext context,
  String code, {
  required String from,
}) async {
  final scope = CardsScope.of(context);
  final note = AppLocalizations.of(context)
      .tempMailCodeCopied('\u2066$code\u2069');
  await Clipboard.setData(ClipboardData(text: code));
  Haptics.success();
  scope.analytics.tempMailCodeCopied(from);
  final messenger = context.mounted ? ScaffoldMessenger.maybeOf(context) : null;
  (messenger ?? scope.push.messenger.currentState)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(note)));
}
