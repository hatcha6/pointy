import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/analytics.dart';
import '../../core/analytics/events.dart';
import '../../core/mail_text.dart';
import '../../core/result.dart';
import '../../data/models/temp_mail.dart';
import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/copy_button.dart';
import '../../shared/empty_state.dart';
import '../../shared/glass_bar.dart';
import '../../shared/grouped.dart';
import '../../shared/haptics.dart';
import '../../shared/motion.dart';
import '../../shared/side_back.dart';
import '../../shared/skeleton.dart';
import 'mail_art.dart';
import 'sender_mark.dart';

/// One mail: its code lifted out on top, ready to copy, its confirmation
/// link as a button, then the text. The subject and sender show at once
/// (the inbox has them); the body follows.
class MailMessagePage extends StatefulWidget {
  const MailMessagePage({super.key, required this.summary});

  final MailSummary summary;

  static Future<void> open(BuildContext context, MailSummary summary) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: screenSettings('temp_mail_message'),
          builder: (_) => MailMessagePage(summary: summary),
        ),
      );

  @override
  State<MailMessagePage> createState() => _MailMessagePageState();
}

class _MailMessagePageState extends State<MailMessagePage> {
  Result<MailMessage>? _result;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    final scope = CardsScope.of(context);
    scope.analytics.tempMailMessageOpened(widget.summary);
    final kept = scope.tempMail.kept(widget.summary);
    if (kept != null) {
      _result = Ok(kept);
    }
    // After this frame: marking it read redraws the inbox beneath.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (kept != null) {
        scope.tempMail.markRead(widget.summary);
      } else {
        _load();
      }
    });
  }

  Future<void> _load() async {
    setState(() => _result = null);
    final result = await CardsScope.of(context).tempMail.open(widget.summary);
    if (mounted) {
      setState(() => _result = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final summary = widget.summary;
    final muted = theme.colorScheme.onSurfaceVariant;
    final result = _result;
    final message = result is Ok<MailMessage> ? result.value : null;
    // The inbox's first words may already carry the code: shown at once.
    final code = message?.code ?? summary.code;
    return SideBack(
      child: Scaffold(
        extendBodyBehindAppBar: GlassBar.extendsBody,
        appBar: GlassBar(title: Text(summary.from.display)),
        body: Builder(
          // Its own context: under SideBack, where the side column is
          // already off the width.
          builder: (context) => MailColumn(
            lead: [
              _Header(summary: summary),
              const SizedBox(height: CardsSpace.lg),
              Sensitive(
                child: SelectableText(
                  summary.subject.isEmpty
                      ? l10n.tempMailNoSubject
                      : summary.subject,
                  textDirection: summary.subject.isEmpty
                      ? null
                      : mailDirection(summary.subject),
                  textAlign: pageSide(context),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (code != null) ...[
                const SizedBox(height: CardsSpace.lg),
                _CodeCard(code: code),
              ],
              if (message?.body.action case final action?) ...[
                const SizedBox(height: CardsSpace.lg),
                _ActionButton(link: action),
              ],
              const SizedBox(height: CardsSpace.lg),
            ],
            children: [
              CardsSwitcher(
                child: switch (result) {
                  null => const _BodySkeleton(),
                  Error() => EmptyState(
                    key: const ValueKey('failed'),
                    icon: Icons.cloud_off_rounded,
                    title: l10n.tempMailMessageFailed,
                    body: l10n.errorNetwork,
                    actionLabel: l10n.retryAction,
                    onAction: _load,
                  ),
                  Ok(:final value) => _Body(
                    key: const ValueKey('body'),
                    message: value,
                  ),
                },
              ),
              const SizedBox(height: CardsSpace.md),
              Text(
                l10n.tempMailMessageFoot,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.summary});

  final MailSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        SenderMark(sender: summary.from, size: 44),
        const SizedBox(width: CardsSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                summary.from.display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              MailAddressText(
                summary.from.address,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: CardsSpace.sm),
        Text(
          mailAgo(
            context,
            summary.receivedAt,
            CardsScope.of(context).tempMail.now(),
          ),
          style: theme.textTheme.labelSmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

/// The code, in large digits, and the button that copies it.
class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shown = mailCodeShown(code);
    return Container(
      padding: const EdgeInsets.all(CardsSpace.lg),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(CardsRadii.card),
      ),
      child: Column(
        children: [
          Text(
            l10n.tempMailCodeLabel,
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: CardsSpace.xs),
          Sensitive(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                shown,
                textDirection: TextDirection.ltr,
                maxLines: 1,
                style: PointyTypography.numeric(theme.textTheme.displaySmall!)
                    .copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 4,
                    ),
              ),
            ),
          ),
          const SizedBox(height: CardsSpace.md),
          CopyButton(
            text: code,
            label: l10n.tempMailCopyCode,
            expand: true,
            onCopied: () =>
                CardsScope.of(context).analytics.tempMailCodeCopied('message'),
          ),
        ],
      ),
    );
  }
}

/// The mail's confirmation link, as the one button it is.
class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.link});

  final MailBodyLink link;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return OutlinedButton.icon(
      onPressed: () => _open(context, link, action: true),
      icon: const Icon(Icons.open_in_new_rounded, size: 18),
      label: Text(l10n.tempMailOpenAction),
    );
  }
}

Future<void> _open(
  BuildContext context,
  MailBodyLink link, {
  required bool action,
}) async {
  Haptics.tap();
  CardsScope.of(context).analytics.tempMailLinkOpened(action: action);
  await launchUrl(link.uri, mode: LaunchMode.externalApplication);
}

/// The text, and the links worth tapping.
class _Body extends StatelessWidget {
  const _Body({super.key, required this.message});

  final MailMessage message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final links = message.body.useful;
    final action = message.body.action;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Grouped(
          children: [
            Padding(
              padding: const EdgeInsets.all(CardsSpace.lg),
              child: Sensitive(
                child: SelectableText(
                  message.body.text,
                  // The mail's own side: an English mail reads from the left.
                  textDirection: mailDirection(message.body.text),
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.7),
                ),
              ),
            ),
            if (message.summary.hasAttachments)
              ListTile(
                leading: const Icon(Icons.attach_file_rounded),
                subtitle: Text(l10n.tempMailAttachments),
              ),
          ],
        ),
        if (links.any((l) => l != action)) ...[
          const SizedBox(height: CardsSpace.lg),
          Grouped(
            title: l10n.tempMailLinksTitle,
            children: [
              for (final link in links)
                if (link != action)
                  ListTile(
                    leading: Icon(
                      Icons.link_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    title: Text(
                      link.label.isEmpty ? link.site : link.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      link.uri.host,
                      textDirection: TextDirection.ltr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _open(context, link, action: false),
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BodySkeleton extends StatelessWidget {
  const _BodySkeleton();

  @override
  Widget build(BuildContext context) => const Grouped(
    children: [
      Padding(
        padding: EdgeInsets.all(CardsSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Skeleton(height: 12),
            SizedBox(height: CardsSpace.sm),
            Skeleton(height: 12),
            SizedBox(height: CardsSpace.sm),
            Skeleton(width: 160, height: 12),
          ],
        ),
      ),
    ],
  );
}
