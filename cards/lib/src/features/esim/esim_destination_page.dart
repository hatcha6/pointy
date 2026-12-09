import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/analytics.dart';
import '../../core/result.dart';
import '../../data/models/esim.dart';
import '../../design/cards_layout.dart';
import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/empty_state.dart';
import '../../shared/haptics.dart';
import '../../shared/money_text.dart';
import '../../shared/pill.dart';
import '../links/cards_link.dart';
import '../../shared/pressable.dart';
import '../../shared/relay_error_text.dart';
import '../../shared/side_back.dart';
import '../../shared/skeleton.dart';
import '../../shared/esim_card_art.dart';
import 'esim_format.dart';
import 'esim_plan_sheet.dart';
import 'esim_share.dart';
import '../../shared/split_page.dart';
import 'esim_store_page.dart';
import 'esim_support_banner.dart';
import '../../shared/glass_bar.dart';
import '../../shared/container_route.dart';

/// One destination: its plans, smallest first, and where they work.
class EsimDestinationPage extends StatefulWidget {
  const EsimDestinationPage({
    super.key,
    required this.destination,
    this.name = '',
    this.country = '',
    this.plan,
  });

  /// Its country, where the tile it was opened from knows it: with [name],
  /// the page shows its banner from the first frame, before its plans come,
  /// so the tile has something to land on.
  final String country;

  final String destination;

  /// A plan a link named: its sheet opens once the page has its plans.
  final String? plan;

  /// Shown until the page's own answer comes.
  final String name;

  static Future<void> open(
    BuildContext context,
    String key, {
    String name = '',
    String country = '',
    String? plan,

    /// The tile it opens out of, and closes back into.
    BuildContext? from,
  }) {
    Widget page(BuildContext _) => EsimDestinationPage(
      destination: key,
      name: name,
      country: country,
      plan: plan,
    );
    final settings = screenSettings('esim_destination');
    return from == null
        ? Navigator.of(context)
              .push(MaterialPageRoute<void>(settings: settings, builder: page))
        : openContainer<void>(
            context,
            from: from,
            settings: settings,
            builder: page,
          );
  }

  @override
  State<EsimDestinationPage> createState() => _EsimDestinationPageState();
}

class _EsimDestinationPageState extends State<EsimDestinationPage> {
  EsimDestination? _destination;
  Object? _error;
  bool _started = false;
  bool _linkedPlanShown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      CardsScope.of(context).esimCompatibility.load();
      _load();
    }
  }

  /// One read at a time: a retry tapped, or a change heard, while one is on
  /// its way is read once more after it (never two at once, never a change
  /// answered by a read that started before it).
  Future<void>? _reading;
  bool _readAgain = false;

  Future<void> _load() {
    if (_reading case final reading?) {
      _readAgain = true;
      return reading;
    }
    return _reading = () async {
      do {
        _readAgain = false;
        await _loadNow();
      } while (_readAgain && mounted);
    }().whenComplete(() => _reading = null);
  }

  /// «حاول مجدداً»: the page shows it is reading again, not the error it had.
  void _retry() {
    setState(() => _error = null);
    _load();
  }

  Future<void> _loadNow() async {
    final esim = CardsScope.of(context).esim;
    if (_destination == null) {
      // The saved copy first: the plans show at once, and offline.
      final kept = await esim.cachedDestination(widget.destination);
      if (!mounted) {
        return;
      }
      if (kept != null && _destination == null) {
        setState(() => _destination = kept);
        _openLinkedPlan();
      }
    }
    final result = await esim.destination(widget.destination);
    if (!mounted) {
      return;
    }
    setState(() {
      switch (result) {
        case Ok(:final value):
          _destination = value;
          _error = null;
        case Error(:final exception):
          _error = exception;
      }
    });
    _openLinkedPlan();
  }

  /// The plan the link named, shown once.
  void _openLinkedPlan() {
    final destination = _destination;
    final wanted = widget.plan;
    if (destination == null || wanted == null || _linkedPlanShown) {
      return;
    }
    _linkedPlanShown = true;
    final plan = destination.plans.where((p) => p.id == wanted).firstOrNull;
    if (plan == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        showEsimPlanSheet(context, destination: destination, plan: plan);
      }
    });
  }

  EsimShelfLink _link() => EsimShelfLink(destination: widget.destination);

  String _title() => _destination?.name ?? widget.name;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final destination = _destination;
    return SideBack(
      actions: [EsimShareButton.side(context, link: _link, title: _title)],
      child: Scaffold(
        extendBodyBehindAppBar: GlassBar.extendsBody,
        appBar: GlassBar(
          title: Text(destination?.name ?? widget.name),
          actions: [EsimShareButton.side(context, link: _link, title: _title)],
        ),
        body: Builder(
          // Its own context: under SideBack, where the side column is
          // already off the width.
          builder: (context) {
            final padding = CardsLayout.page(
              context,
              top: CardsSpace.sm,
              bottom: MediaQuery.paddingOf(context).bottom + CardsSpace.xl,
            );
            if (destination == null) {
              return _error != null
                  ? EmptyState(
                      icon: Icons.cloud_off_rounded,
                      title: l10n.esimLoadFailed,
                      body: relayErrorText(l10n, _error!),
                      actionLabel: l10n.esimTryAgain,
                      onAction: _retry,
                    )
                  : ListView(
                      padding: padding,
                      children: [
                        // What is already known of it, at once.
                        if (widget.country.isNotEmpty) ...[
                          ContainerLanding(
                            same: false,
                            radius: CardsRadii.card,
                            child: EsimHero(
                              name: widget.name,
                              country: widget.country,
                              height: SplitPage.of(context) ? 220 : 148,
                            ),
                          ),
                          const SizedBox(height: CardsSpace.lg),
                        ],
                        for (var i = 0; i < 5; i++)
                          const Padding(
                            padding: EdgeInsets.only(bottom: CardsSpace.md),
                            child: Skeleton(
                              height: 92,
                              radius: CardsRadii.card,
                            ),
                          ),
                      ],
                    );
            }
            final wide = SplitPage.of(context);
            final hero = ContainerLanding(
              same: false,
              radius: CardsRadii.card,
              child: EsimHero(
                name: destination.name,
                country: destination.country,
                height: wide ? 220 : 148,
              ),
            );
            final severalNetworks =
                destination.plans.map((p) => p.operator).toSet().length > 1;
            final plans = [
              // The relay could not be reached: these are the plans and
              // prices as this device last read them.
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: CardsSpace.md),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Pill(
                      text: l10n.savedShelfNote,
                      tone: PillTone.warning,
                      icon: Icons.cloud_off_rounded,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: CardsSpace.md),
                child: Text(
                  l10n.esimPlansTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final plan in destination.plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: CardsSpace.md),
                  child: _PlanCard(
                    plan: plan,
                    showOperator: severalNetworks,
                    onTap: () {
                      Haptics.tap();
                      showEsimPlanSheet(
                        context,
                        destination: destination,
                        plan: plan,
                      );
                    },
                  ),
                ),
            ];
            final coverage = destination.countries.isEmpty
                ? null
                : _Coverage(destination: destination);
            if (wide) {
              return SplitPage(
                start: Builder(
                  builder: (context) => ListView(
                    padding: CardsLayout.page(
                      context,
                      top: CardsSpace.sm,
                      bottom:
                          MediaQuery.paddingOf(context).bottom + CardsSpace.xl,
                    ),
                    children: [
                      hero,
                      const SizedBox(height: CardsSpace.lg),
                      const EsimSupportBanner(),
                      ?coverage,
                      const SizedBox(height: CardsSpace.xl),
                      const EsimHowItWorks(),
                    ],
                  ),
                ),
                end: ListView(
                  padding: EdgeInsets.fromLTRB(
                    CardsSpace.gutter,
                    // Under a glass bar the body runs beneath, the list
                    // starts clear of it.
                    CardsSpace.sm + MediaQuery.paddingOf(context).top,
                    CardsSpace.gutter,
                    MediaQuery.paddingOf(context).bottom + CardsSpace.xl,
                  ),
                  children: plans,
                ),
              );
            }
            return ListView(
              padding: padding,
              children: [
                hero,
                const SizedBox(height: CardsSpace.lg),
                const EsimSupportBanner(),
                ...plans,
                ?coverage,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.onTap,
    required this.showOperator,
  });

  final EsimPlan plan;

  /// Two networks sell the same plan here: say whose this is.
  final bool showOperator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(CardsSpace.lg),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(CardsRadii.card),
          boxShadow: CardsShadows.raised,
          border: Border.all(
            color: scheme.outline.withValues(alpha: 0.6),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                plan.unlimited
                    ? Icons.all_inclusive_rounded
                    : Icons.signal_cellular_alt_rounded,
                size: 22,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: CardsSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: CardsSpace.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      plan.unlimited
                          ? Text(
                              l10n.esimUnlimited,
                              style: theme.textTheme.titleLarge,
                            )
                          : EsimLtr(
                              plan.data,
                              style: theme.textTheme.titleLarge,
                            ),
                      if (plan.promo case final promo?)
                        Pill(
                          text: esimPromoLabel(l10n, promo),
                          tone: PillTone.promo,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.esimValidDays(plan.days),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (showOperator && plan.operator.isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: EsimLtr(
                        plan.operator,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (plan.voice > 0 || plan.text > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      l10n.esimVoiceAndText(plan.voice, plan.text),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (!plan.available) ...[
                    const SizedBox(height: 2),
                    Text(
                      l10n.itemUnavailableAction,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: CardsSpace.sm),
            // The price as the thing to press, the regular one struck over it.
            // At the largest text it shrinks before it pushes the plan out.
            // It sits at the card's far edge: a loose share of the row left
            // it floating in the middle of a wide card.
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (plan.promo != null && plan.regularPrice != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: CardsSpace.sm,
                          bottom: 2,
                        ),
                        child: Text(
                          formatMoney(l10n, plan.regularPrice!),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ),
                    _price(context),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _price(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: CardsSpace.md + 2,
        vertical: CardsSpace.sm + 1,
      ),
      decoration: BoxDecoration(
        // A plan not on sale now keeps its price, quietly.
        color: plan.available ? scheme.primary : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(CardsRadii.pill),
      ),
      child: Text(
        formatMoney(l10n, plan.price),
        style: theme.textTheme.labelLarge?.copyWith(
          color: plan.available ? scheme.onPrimary : scheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Where it works: one country's networks, or a region's countries.
class _Coverage extends StatelessWidget {
  const _Coverage({required this.destination});

  final EsimDestination destination;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final countries = destination.countries;
    final comma = l10n.localeName == 'ar' ? '، ' : ', ';
    final text = countries.length == 1
        ? countries.first.networks.join(comma)
        : [for (final c in countries) c.name].join(comma);
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: CardsSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            countries.length == 1
                ? l10n.esimNetworks
                : l10n.esimCountriesCount(countries.length),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: CardsSpace.xs),
          Text(text, style: muted),
        ],
      ),
    );
  }
}
