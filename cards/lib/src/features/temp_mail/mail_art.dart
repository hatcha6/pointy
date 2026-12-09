import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../../../l10n/generated/app_localizations.dart';
import '../../design/cards_layout.dart';
import '../../design/cards_tokens.dart';
import '../../shared/split_page.dart';

/// The deep indigo every mail surface is painted on: its own colour on the
/// shelf, as the eSIM banner has its sky.
const mailDeep = [Color(0xFF4F46E5), Color(0xFF3730A3), Color(0xFF1E1B4B)];

/// The amber of a kicker on [mailDeep].
const mailAmber = Color(0xFFF7C777);

/// [mailDeep] as a card's fill.
const mailGradient = LinearGradient(
  begin: AlignmentDirectional.topStart,
  end: AlignmentDirectional.bottomEnd,
  colors: mailDeep,
  stops: [0, 0.55, 1],
);

/// An address, left to right in any language, never wrapped: shrunk to fit
/// rather than cut, since a cut address is a wrong one.
class MailAddressText extends StatelessWidget {
  const MailAddressText(this.address, {super.key, this.style});

  final String address;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      address,
      maxLines: 1,
      textDirection: TextDirection.ltr,
      style: style,
    ),
  );
}

/// How long ago [at] was, as the inbox says it: minutes for the box's hour,
/// the time of day after.
String mailAgo(BuildContext context, DateTime at, DateTime now) {
  final l10n = AppLocalizations.of(context);
  final minutes = now.difference(at).inMinutes;
  if (minutes < 1) {
    return l10n.tempMailNow;
  }
  if (minutes < 60) {
    return l10n.tempMailMinutesAgo(minutes);
  }
  return MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(at));
}

/// The column every state of the box sits in: a phone's width, centred,
/// clear of the glass bar it runs under and of the iPhone Duo's side column
/// ([CardsLayout.page], as every page has it). On a wide screen (the Duo
/// open on its side, a tablet) [lead] stands on the leading side and
/// [children] scroll beside it ([SplitPage]); on a phone, one under the
/// other.
class MailColumn extends StatelessWidget {
  const MailColumn({
    super.key,
    this.lead = const [],
    required this.children,
    this.onRefresh,
  });

  /// The page's picture and main action: the leading side when split.
  final List<Widget> lead;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    if (lead.isNotEmpty && SplitPage.of(context)) {
      return SplitPage(
        start: Builder(
          builder: (context) => _list(
            context,
            CardsLayout.page(
              context,
              top: CardsSpace.md,
              bottom: _foot(context),
            ),
            lead,
          ),
        ),
        end: Builder(
          builder: (context) => _list(
            context,
            EdgeInsets.fromLTRB(
              CardsSpace.gutter,
              // Under a glass bar the body runs beneath: start clear of it.
              CardsSpace.md + MediaQuery.paddingOf(context).top,
              CardsSpace.gutter,
              _foot(context),
            ),
            children,
            onRefresh,
          ),
        ),
      );
    }
    return _list(
      context,
      CardsLayout.page(context, top: CardsSpace.md, bottom: _foot(context)),
      [...lead, ...children],
      onRefresh,
    );
  }

  static double _foot(BuildContext context) =>
      CardsSpace.huge + MediaQuery.paddingOf(context).bottom;

  static Widget _list(
    BuildContext context,
    EdgeInsets padding,
    List<Widget> children, [
    Future<void> Function()? onRefresh,
  ]) {
    // One column, built whole: a box holds a page of mail at most, and the
    // credit at its foot is there for whoever looks for it.
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ],
    );
    return onRefresh == null
        ? list
        : RefreshIndicator.adaptive(
            edgeOffset: MediaQuery.paddingOf(context).top,
            onRefresh: onRefresh,
            child: list,
          );
  }
}

/// The direction a mail's own words read in: most mail is English, and
/// shown right to left its punctuation lands on the wrong side
/// ("،Hey noor").
TextDirection mailDirection(String text) =>
    Bidi.detectRtlDirectionality(text) ? TextDirection.rtl : TextDirection.ltr;

/// The page's own side, for a mail's line that keeps its direction but lines
/// up with the rest of the page (a subject under an Arabic header).
TextAlign pageSide(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl
    ? TextAlign.right
    : TextAlign.left;

/// The minutes left, on a glass capsule; redrawn twice a minute.
class MailCountdown extends StatefulWidget {
  const MailCountdown({super.key, required this.until, required this.clock});

  final DateTime until;
  final DateTime Function() clock;

  @override
  State<MailCountdown> createState() => _MailCountdownState();
}

class _MailCountdownState extends State<MailCountdown> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.until.difference(widget.clock());
    // Rounded up: «يبقى دقيقة» until the very end, never «ينتهي الآن» early.
    final minutes = left.isNegative ? 0 : (left.inSeconds / 60).ceil();
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: CardsSpace.sm + 2,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(CardsRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.timer_outlined, size: 14, color: Colors.white),
          const SizedBox(width: CardsSpace.xs),
          Flexible(
            child: Text(
              AppLocalizations.of(context).tempMailMinutesLeft(minutes),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// A code as it is shown: six digits read as two threes, as a phone shows an
/// SMS code. It is always copied without the space.
String mailCodeShown(String code) =>
    code.length == 6 && int.tryParse(code) != null
    ? '${code.substring(0, 3)} ${code.substring(3)}'
    : code;
