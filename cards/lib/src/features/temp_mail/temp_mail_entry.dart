import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/events.dart';
import '../../data/models/temp_mail.dart';
import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/container_route.dart';
import '../../shared/copy_button.dart';
import '../../shared/haptics.dart';
import '../../shared/pressable.dart';
import 'mail_art.dart';
import 'mail_banner_art.dart';
import 'temp_mail_model.dart';
import 'temp_mail_page.dart';

/// The shelf's door to «بريد مؤقت»: a picture-led banner, cut like the eSIM
/// one, in three looks. With no box it sells the idea; with a box it shows
/// the address and the time left; once a code has come it shows the code
/// with a copy button, so a customer back from a site copies it from the
/// shelf without opening anything.
class TempMailEntry extends StatefulWidget {
  const TempMailEntry({super.key});

  @override
  State<TempMailEntry> createState() => _TempMailEntryState();
}

class _TempMailEntryState extends State<TempMailEntry> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      // Decoded before the banner scrolls into view, so its picture is there
      // at once.
      if (CardsScope.of(context).tempMail.available) {
        precacheImage(const AssetImage(mailBannerStillAsset), context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final mail = CardsScope.of(context).tempMail;
    if (!mail.available) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: mail,
      // Placed on the shelf by [HomeBanners], beside the eSIM one.
      builder: (context, _) => Pressable(
        semanticLabel: AppLocalizations.of(context).tempMailEntryTitle,
        onTap: () {
          Haptics.tap();
          TempMailPage.open(context, source: 'home', from: context);
        },
        // The box opens out of the banner.
        child: ContainerSource(child: TempMailBanner(mail: mail)),
      ),
    );
  }
}

/// What the banner shows.
enum _Look { intro, live, code }

/// The banner itself, laid out by its own width rather than the screen's:
/// a narrow phone keeps the picture and the action and drops the line, a
/// tablet's or a desktop's shelf gets a larger picture and the perks.
class TempMailBanner extends StatelessWidget {
  const TempMailBanner({super.key, required this.mail});

  final TempMail mail;

  /// The newest code not yet seen, in a box that is open.
  MailSummary? get _fresh {
    if (mail.stage != TempMailStage.live) {
      return null;
    }
    for (final message in mail.messages) {
      if (message.code != null && !mail.isRead(message)) {
        return message;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final fresh = _fresh;
    final look = fresh != null
        ? _Look.code
        : mail.stage == TempMailStage.live
        ? _Look.live
        : _Look.intro;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final wide = width >= 600;
        final compact = width < 340;
        final art = wide
            ? math.min(width * 0.34, 300.0)
            : compact
            ? 112.0
            : (width * 0.4).clamp(128.0, 176.0);
        final inset = wide ? CardsSpace.xxl : CardsSpace.lg + CardsSpace.xs;
        final slip = switch (look) {
          _Look.code => mailCodeShown(fresh!.code!),
          // A box listening: the slip waits for its code.
          _Look.live => '••• •••',
          _Look.intro => '482 913',
        };
        return Container(
          clipBehavior: Clip.antiAlias,
          constraints: BoxConstraints(
            minHeight: wide
                ? 248
                : compact
                ? 164
                : 184,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(CardsRadii.card),
            boxShadow: CardsShadows.hero,
            gradient: mailGradient,
          ),
          child: Stack(
            children: [
              PositionedDirectional(
                end: -art * 0.04,
                top: 0,
                bottom: 0,
                width: art,
                child: ExcludeSemantics(child: MailArt(code: slip)),
              ),
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  inset,
                  inset,
                  art + CardsSpace.xs,
                  inset,
                ),
                child: _Words(
                  look: look,
                  mail: mail,
                  fresh: fresh,
                  wide: wide,
                  compact: compact,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.look,
    required this.mail,
    required this.fresh,
    required this.wide,
    required this.compact,
  });

  final _Look look;
  final TempMail mail;
  final MailSummary? fresh;
  final bool wide;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final soft = Colors.white.withValues(alpha: 0.82);
    final headline =
        (wide
                ? text.headlineSmall
                : compact
                ? text.titleMedium
                : text.titleLarge)
            ?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              height: 1.25,
            );
    final line = (wide ? text.bodyLarge : text.bodySmall)?.copyWith(
      color: soft,
    );
    final gap = SizedBox(height: wide ? CardsSpace.sm : CardsSpace.xs);
    final box = mail.box;
    final children = switch (look) {
      _Look.intro => [
        _Kicker(
          lead: const Icon(
            Icons.auto_awesome_rounded,
            size: 14,
            color: mailAmber,
          ),
          text: '${l10n.tempMailEntryKicker} · ${l10n.tempMailEntryFree}',
        ),
        gap,
        Text(l10n.tempMailEntryTitle, style: headline),
        if (!compact) ...[
          gap,
          Text(
            l10n.tempMailEntryBody,
            style: line,
            maxLines: wide ? 3 : 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        if (wide) ...[const SizedBox(height: CardsSpace.md), const _Perks()],
        SizedBox(height: wide ? CardsSpace.lg : CardsSpace.md),
        _Action(label: l10n.tempMailEntryAction, wide: wide),
      ],
      _Look.live => [
        _Kicker(
          lead: const _Dot(Color(0xFF4ADE80)),
          text: l10n.tempMailEntryLive,
        ),
        gap,
        if (box != null) MailAddressText(box.address, style: headline),
        gap,
        Wrap(
          spacing: CardsSpace.sm,
          runSpacing: CardsSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (box != null)
              MailCountdown(until: box.expiresAt, clock: mail.now),
            if (!compact)
              Text(
                l10n.tempMailUnread(mail.unread),
                style: line?.copyWith(
                  color: mail.unread > 0 ? mailAmber : soft,
                  fontWeight: mail.unread > 0 ? FontWeight.w700 : null,
                ),
              ),
          ],
        ),
        SizedBox(height: wide ? CardsSpace.lg : CardsSpace.md),
        _Action(label: l10n.tempMailEntryAction, wide: wide),
      ],
      _Look.code => [
        _Kicker(
          lead: const _Dot(mailAmber),
          text: l10n.tempMailEntryCodeFrom(fresh!.from.display),
        ),
        gap,
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            mailCodeShown(fresh!.code!),
            maxLines: 1,
            textDirection: TextDirection.ltr,
            style:
                PointyTypography.numeric(
                  (wide ? text.displaySmall : text.headlineMedium)!,
                ).copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
          ),
        ),
        SizedBox(height: wide ? CardsSpace.lg : CardsSpace.md),
        CopyButton(
          text: fresh!.code!,
          label: l10n.tempMailCopyCode,
          style: CopyButtonStyle.onDeep,
          deep: mailDeep[1],
          onCopied: () {
            CardsScope.of(context).analytics.tempMailCodeCopied('home');
            // Seen: once the tick has shown, the banner goes back to the box.
            final copied = fresh!;
            unawaited(
              Future<void>.delayed(
                const Duration(milliseconds: 1600),
                () => mail.markRead(copied),
              ),
            );
          },
        ),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: children,
    );
  }
}

/// The small capsule over the banner's title.
class _Kicker extends StatelessWidget {
  const _Kicker({required this.lead, required this.text});

  final Widget lead;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: CardsSpace.sm + 2,
      vertical: 4,
    ),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(CardsRadii.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        lead,
        const SizedBox(width: CardsSpace.xs + 2),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// A still dot: a box that listens, a code that came. Still on purpose: a
/// pulse would repaint the shelf's banner for as long as it shows.
class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// The banner's action: what a tap anywhere on it does, drawn as a button.
class _Action extends StatelessWidget {
  const _Action({required this.label, required this.wide});

  final String label;
  final bool wide;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: wide ? CardsSpace.xl : CardsSpace.md + 2,
      vertical: wide ? 11 : 8,
    ),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(CardsRadii.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(color: mailDeep[1], fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: CardsSpace.xs),
        Icon(
          Icons.adaptive.arrow_forward_rounded,
          size: 16,
          color: mailDeep[1],
        ),
      ],
    ),
  );
}

/// What the box spares a customer, on a wide banner.
class _Perks extends StatelessWidget {
  const _Perks();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: Colors.white.withValues(alpha: 0.92),
      fontWeight: FontWeight.w600,
    );
    return Wrap(
      spacing: CardsSpace.lg,
      runSpacing: CardsSpace.xs,
      children: [
        for (final perk in [
          l10n.tempMailPerkInstantTitle,
          l10n.tempMailPerkCodeTitle,
          l10n.tempMailPerkGoneTitle,
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.check_circle_rounded,
                size: 16,
                color: mailAmber,
              ),
              const SizedBox(width: CardsSpace.xs),
              Text(perk, style: style),
            ],
          ),
      ],
    );
  }
}
