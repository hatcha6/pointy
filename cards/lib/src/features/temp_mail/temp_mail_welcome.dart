import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../data/api/mail_tm_api.dart';
import '../../design/cards_tokens.dart';
import '../../shared/container_route.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped.dart';
import '../../shared/micro.dart';
import '../shell/get_app_banner.dart';
import '../../shared/split_page.dart';
import 'mail_art.dart';
import 'mail_banner_art.dart';
import 'temp_mail_model.dart';

/// The web app: mail.tm answers its own site only, so the box is the phone
/// apps'.
class TempMailUnavailable extends StatelessWidget {
  const TempMailUnavailable({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final store = GetAppBanner.storeFor(context);
    return EmptyState(
      icon: Icons.mark_email_unread_rounded,
      title: l10n.tempMailUnavailableTitle,
      body: l10n.tempMailUnavailableBody,
      actionLabel: store == null ? null : l10n.getAppAction,
      onAction: store == null
          ? null
          : () => launchUrl(store, mode: LaunchMode.externalApplication),
    );
  }
}

/// No address (yet, or any more): what the box is for, what it is not for,
/// and one button.
class TempMailWelcome extends StatelessWidget {
  const TempMailWelcome({
    super.key,
    required this.mail,
    required this.onCreate,
  });

  final TempMail mail;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ended = mail.stage == TempMailStage.ended;
    Widget perk(IconData icon, String title, String body) => ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title),
      subtitle: Text(body),
    );
    return MailColumn(
      lead: [
        const ContainerLanding(
          same: false,
          radius: CardsRadii.card,
          child: _EnvelopeCard(),
        ),
        const SizedBox(height: CardsSpace.xl),
        Text(
          ended ? l10n.tempMailEndedTitle : l10n.tempMailWelcomeTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: CardsSpace.sm),
        Text(
          ended ? l10n.tempMailEndedBody : l10n.tempMailWelcomeBody,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: CardsSpace.xl),
      ],
      children: [
        if (!ended) ...[
          Grouped(
            children: [
              perk(
                Icons.bolt_rounded,
                l10n.tempMailPerkInstantTitle,
                l10n.tempMailPerkInstantBody,
              ),
              perk(
                Icons.pin_rounded,
                l10n.tempMailPerkCodeTitle,
                l10n.tempMailPerkCodeBody,
              ),
              perk(
                Icons.timer_outlined,
                l10n.tempMailPerkGoneTitle,
                l10n.tempMailPerkGoneBody,
              ),
            ],
          ),
          const SizedBox(height: CardsSpace.md),
          const _Caution(),
          const SizedBox(height: CardsSpace.xl),
        ],
        BusyButton(
          busy:
              mail.stage == TempMailStage.creating ||
              mail.stage == TempMailStage.loading,
          onPressed: onCreate,
          child: Text(
            ended ? l10n.tempMailNewAddress : l10n.tempMailCreateAction,
          ),
        ),
        if (mail.problem case final problem?) ...[
          const SizedBox(height: CardsSpace.md),
          AppearRise(child: _ProblemNote(problem: problem)),
        ],
        const SizedBox(height: CardsSpace.lg),
        const MailCredit(),
      ],
    );
  }
}

/// The deep card at the top of the welcome: the banner's picture, larger,
/// so the banner it opens out of lands on itself. Taller when it has a side
/// of the page to itself.
class _EnvelopeCard extends StatelessWidget {
  const _EnvelopeCard();

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: SplitPage.of(context) ? 1.3 : 2,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(CardsRadii.card),
        gradient: mailGradient,
        boxShadow: CardsShadows.hero,
      ),
      child: const Padding(
        padding: EdgeInsets.all(CardsSpace.md),
        child: ExcludeSemantics(child: MailArt(code: '482 913')),
      ),
    ),
  );
}

/// Why the address was not made: a passing problem in soft amber that says
/// try again, as checkout words it.
class _ProblemNote extends StatelessWidget {
  const _ProblemNote({required this.problem});

  final TempMailProblem problem;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = switch (problem) {
      TempMailProblem.busy => l10n.tempMailBusy,
      TempMailProblem.network => l10n.errorNetwork,
      TempMailProblem.failed => l10n.tempMailFailed,
    };
    final amber = theme.brightness == Brightness.dark
        ? const Color(0xFF3A2E12)
        : const Color(0xFFFFF4DC);
    final ink = theme.brightness == Brightness.dark
        ? const Color(0xFFF7C777)
        : const Color(0xFF7A4B00);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(CardsSpace.md),
        decoration: BoxDecoration(
          color: amber,
          borderRadius: BorderRadius.circular(CardsRadii.tile),
        ),
        child: Row(
          children: [
            Icon(Icons.wifi_tethering_error_rounded, size: 20, color: ink),
            const SizedBox(width: CardsSpace.sm),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the box must never be used for.
class _Caution extends StatelessWidget {
  const _Caution();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(CardsSpace.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(CardsRadii.tile),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 20,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: CardsSpace.sm),
          Expanded(
            child: Text(
              AppLocalizations.of(context).tempMailCaution,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The visible link back mail.tm's terms ask for.
class MailCredit extends StatelessWidget {
  const MailCredit({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(AppLocalizations.of(context).tempMailCredit, style: muted),
          TextButton(
            onPressed: () =>
                launchUrl(MailTmApi.site, mode: LaunchMode.externalApplication),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: CardsSpace.xs),
            ),
            child: const Text('mail.tm', textDirection: TextDirection.ltr),
          ),
        ],
      ),
    );
  }
}
