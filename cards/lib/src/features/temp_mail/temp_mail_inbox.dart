import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/analytics.dart';
import '../../core/analytics/events.dart';
import '../../data/models/temp_mail.dart';
import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/container_route.dart';
import '../../shared/copy_button.dart';
import '../../shared/grouped.dart';
import '../../shared/micro.dart';
import '../../shared/skeleton.dart';
import 'mail_art.dart';
import 'mail_message_page.dart';
import 'mail_row.dart';
import 'temp_mail_model.dart';
import 'temp_mail_welcome.dart';

/// A live address and its mail.
class TempMailInbox extends StatelessWidget {
  const TempMailInbox({super.key, required this.mail, required this.onCreate});

  final TempMail mail;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final box = mail.box!;
    final messages = mail.messages;
    return MailColumn(
      onRefresh: mail.refresh,
      lead: [
        ContainerLanding(
          same: false,
          radius: CardsRadii.card,
          child: _AddressCard(box: box, clock: mail.now, onCreate: onCreate),
        ),
        const SizedBox(height: CardsSpace.xl),
      ],
      children: [
        if (messages.isEmpty)
          const _Waiting()
        else
          Grouped(
            title: l10n.tempMailInboxTitle,
            children: [
              for (final (i, m) in messages.indexed)
                AppearRise(
                  key: ValueKey(m.id),
                  delay: Duration(milliseconds: 40 * i.clamp(0, 6)),
                  child: MailRow(
                    message: m,
                    read: mail.isRead(m),
                    onTap: () => MailMessagePage.open(context, m),
                  ),
                ),
            ],
          ),
        const SizedBox(height: CardsSpace.lg),
        const MailCredit(),
      ],
    );
  }
}

/// The address, big and copyable, and how long it lives.
class _AddressCard extends StatelessWidget {
  const _AddressCard({
    required this.box,
    required this.clock,
    required this.onCreate,
  });

  final MailBox box;
  final DateTime Function() clock;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final white = Colors.white.withValues(alpha: 0.82);
    final analytics = CardsScope.of(context).analytics;
    return Container(
      padding: const EdgeInsets.all(CardsSpace.lg + CardsSpace.xs),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(CardsRadii.card),
        boxShadow: CardsShadows.hero,
        gradient: mailGradient,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.tempMailAddressLabel,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: mailAmber,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              MailCountdown(until: box.expiresAt, clock: clock),
            ],
          ),
          const SizedBox(height: CardsSpace.sm),
          Sensitive(
            child: MailAddressText(
              box.address,
              style: theme.textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: CardsSpace.xs),
          Text(
            l10n.tempMailAddressHint,
            style: theme.textTheme.bodySmall?.copyWith(color: white),
          ),
          const SizedBox(height: CardsSpace.lg),
          Row(
            children: [
              Expanded(
                child: CopyButton(
                  text: box.address,
                  label: l10n.tempMailCopyAddress,
                  style: CopyButtonStyle.onDeep,
                  deep: mailDeep[1],
                  onCopied: analytics.tempMailAddressCopied,
                ),
              ),
              const SizedBox(width: CardsSpace.sm),
              OutlinedButton.icon(
                onPressed: onCreate,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                  minimumSize: const Size(0, 44),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(l10n.tempMailNewAddress),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// An empty box listening: a breathing dot, and two rows still to come.
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget ghost() => Padding(
      padding: const EdgeInsets.all(CardsSpace.lg),
      child: Row(
        children: [
          const Skeleton(width: 40, height: 40, radius: 20),
          const SizedBox(width: CardsSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Skeleton(width: 110, height: 12),
                SizedBox(height: CardsSpace.sm),
                Skeleton(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
    return Grouped(
      title: l10n.tempMailInboxTitle,
      children: [
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.all(CardsSpace.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: _Breathing(),
                ),
                const SizedBox(width: CardsSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.tempMailWaitingTitle,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: CardsSpace.xs),
                      Text(
                        l10n.tempMailWaitingBody,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ghost(),
        ghost(),
      ],
    );
  }
}

/// A dot that breathes while the box listens.
class _Breathing extends StatefulWidget {
  const _Breathing();

  @override
  State<_Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<_Breathing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// Made once: one made in `build` would listen to [_pulse] for good.
  late final Animation<double> _opacity = _pulse.drive(
    Tween(begin: 0.35, end: 1.0),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse
        ..stop()
        ..value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        shape: BoxShape.circle,
      ),
    ),
  );
}
