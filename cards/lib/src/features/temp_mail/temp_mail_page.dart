import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/analytics.dart';
import '../../core/analytics/events.dart';
import '../../shared/cards_scope.dart';
import '../../shared/container_route.dart';
import '../../shared/glass_bar.dart';
import '../../shared/haptics.dart';
import '../../shared/motion.dart';
import '../../shared/side_back.dart';
import '../links/cards_link.dart';
import 'mail_message_page.dart';
import 'temp_mail_inbox.dart';
import 'temp_mail_model.dart';
import 'temp_mail_welcome.dart';

/// «بريد مؤقت»: the address on top, its mail under it. What the shelf's
/// banner, a `/mail` link and an arrival's banner open.
class TempMailPage extends StatefulWidget {
  const TempMailPage({super.key, required this.source, this.message});

  /// What opened it, for analytics: home, link, notice.
  final String source;

  /// A mail to open over it at once (an arrival's banner names one).
  final String? message;

  static Future<void> open(
    BuildContext context, {
    required String source,
    String? message,
    BuildContext? from,
  }) => Navigator.of(context).push(
    routeFrom<void>(
      from,
      settings: RouteSettings(
        name: const MailLink().location,
        arguments: const ScreenName('temp_mail'),
      ),
      builder: (_) => TempMailPage(source: source, message: message),
    ),
  );

  @override
  State<TempMailPage> createState() => _TempMailPageState();
}

class _TempMailPageState extends State<TempMailPage> {
  late final TempMail _mail = CardsScope.of(context).tempMail;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    CardsScope.of(context).analytics.tempMailOpened(widget.source);
    _mail.onScreen = _onScreen;
    unawaited(_openNamed());
  }

  bool _onScreen() => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  /// Opens the mail the link names, once the box is read.
  Future<void> _openNamed() async {
    final id = widget.message;
    await _mail.ensureLoaded();
    if (id == null || !mounted) {
      return;
    }
    if (_mail.find(id) == null) {
      await _mail.refresh();
    }
    final summary = _mail.find(id);
    if (summary != null && mounted) {
      unawaited(MailMessagePage.open(context, summary));
    }
  }

  @override
  void dispose() {
    if (_mail.onScreen == _onScreen) {
      _mail.onScreen = null;
    }
    super.dispose();
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final sure = await _confirm(
      title: l10n.tempMailDeleteTitle,
      body: l10n.tempMailDeleteBody,
      action: l10n.deleteAction,
    );
    if (sure) {
      Haptics.warning();
      await _mail.delete();
    }
  }

  /// A new address; asked first when this one has mail that would go.
  Future<void> _create() async {
    if (_mail.box != null && _mail.messages.isNotEmpty) {
      final l10n = AppLocalizations.of(context);
      final sure = await _confirm(
        title: l10n.tempMailReplaceTitle,
        body: l10n.tempMailReplaceBody,
        action: l10n.tempMailNewAddress,
      );
      if (!sure) {
        return;
      }
    }
    await _mail.create();
    if (_mail.box != null) {
      Haptics.success();
    } else if (_mail.problem != null) {
      Haptics.warning();
    }
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
  }) async {
    final l10n = AppLocalizations.of(context);
    final sure = await showCardsDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(action),
          ),
        ],
      ),
    );
    return sure ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _mail,
      builder: (context, _) {
        final actions = [
          if (_mail.box != null)
            SideAction(
              symbol: 'trash',
              icon: Icons.delete_outline_rounded,
              tooltip: l10n.tempMailDeleteAction,
              onPressed: (_) => _delete(),
            ),
        ];
        // On the iPhone Duo the bar keeps only its title: delete stands in
        // the side column, under back.
        return SideBack(
          actions: actions,
          child: Scaffold(
            extendBodyBehindAppBar: GlassBar.extendsBody,
            appBar: GlassBar(title: Text(l10n.tempMailTitle), actions: actions),
            body: Builder(
              // Its own context: under SideBack, where the side column is
              // already off the width.
              builder: (context) => CardsSwitcher(
                child: switch (_mail.stage) {
                  TempMailStage.unavailable => const TempMailUnavailable(),
                  TempMailStage.live => TempMailInbox(
                    key: const ValueKey('box'),
                    mail: _mail,
                    onCreate: _create,
                  ),
                  _ => TempMailWelcome(
                    key: const ValueKey('welcome'),
                    mail: _mail,
                    onCreate: _create,
                  ),
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
