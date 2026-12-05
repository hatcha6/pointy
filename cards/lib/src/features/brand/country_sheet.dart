import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/analytics/analytics.dart';
import '../../design/cards_tokens.dart';
import '../../shared/pressable.dart';
import '../../shared/search_field.dart';
import 'choice_chip.dart';
import 'country_choice.dart';

/// Every country a brand is sold in, to choose one: a sheet over the page,
/// so the card and its values stay where the buyer left them. Returns the
/// chosen country's code, or null when dismissed.
Future<String?> showCountrySheet(
  BuildContext context, {
  required List<CountryOption> options,
  required String? selected,
  List<String> recent = const [],
}) => showModalBottomSheet<String>(
  context: context,
  routeSettings: screenSettings('country_picker'),
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) =>
      CountrySheet(options: options, selected: selected, recent: recent),
);

class CountrySheet extends StatefulWidget {
  const CountrySheet({
    super.key,
    required this.options,
    required this.selected,
    this.recent = const [],
    this.initialQuery = '',
  });

  final List<CountryOption> options;
  final String? selected;

  /// The buyer's recent countries, most recent first.
  final List<String> recent;

  /// What the search field opens with (the preview's searching state).
  final String initialQuery;

  @override
  State<CountrySheet> createState() => _CountrySheetState();
}

/// One row of the sheet's list: a heading or a country.
typedef _Row = ({String? heading, CountryOption? option});

class _CountrySheetState extends State<CountrySheet> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late String _text = widget.initialQuery;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool get _searchable => widget.options.length > kSearchCountryLimit;

  List<_Row> _rows(AppLocalizations l10n) {
    if (_text.trim().isNotEmpty) {
      return [
        for (final option in searchCountries(widget.options, _text))
          (heading: null, option: option),
      ];
    }
    if (!_searchable) {
      return [
        for (final option in sortCountries(widget.options))
          (heading: null, option: option),
      ];
    }
    final byCode = {for (final o in widget.options) o.code: o};
    final recent = [
      for (final code in widget.recent)
        if (byCode[code] case final option? when option.available) option,
    ].take(4).toList();
    final popular = [
      for (final code in kPopularCountryCodes)
        if (byCode[code] case final option?
            when option.available && !recent.contains(option))
          option,
    ].take(4).toList();
    return [
      if (recent.isNotEmpty) ...[
        (heading: l10n.countryRecent, option: null),
        for (final option in recent) (heading: null, option: option),
      ],
      if (popular.isNotEmpty) ...[
        (heading: l10n.countryMostChosen, option: null),
        for (final option in popular) (heading: null, option: option),
      ],
      if (widget.options.length >= kLetteredCountryLimit)
        for (final (letter, group) in letterGroups(widget.options)) ...[
          (heading: letter, option: null),
          for (final option in group) (heading: null, option: option),
        ]
      else ...[
        if (recent.isNotEmpty || popular.isNotEmpty)
          (heading: l10n.countryAll, option: null),
        for (final option in sortCountries(widget.options))
          (heading: null, option: option),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final rows = _rows(l10n);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final list = rows.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(CardsSpace.xl),
            child: Text(
              l10n.countryNoMatch,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : ListView.builder(
            shrinkWrap: !_searchable,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              CardsSpace.gutter,
              0,
              CardsSpace.gutter,
              CardsSpace.xl + keyboard,
            ),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              if (row.option case final option?) {
                return CountryRow(
                  option: option,
                  selected: option.code == widget.selected,
                  onTap: () => Navigator.of(context).pop(option.code),
                );
              }
              return _Heading(row.heading!, first: index == 0);
            },
          );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            CardsSpace.gutter,
            0,
            CardsSpace.gutter,
            CardsSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.countryPickerTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(
                '${widget.options.length}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (_searchable)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              CardsSpace.gutter,
              0,
              CardsSpace.gutter,
              CardsSpace.sm,
            ),
            child: CardsSearchField(
              controller: _query,
              hint: l10n.countrySearchHint,
              onChanged: (text) => setState(() => _text = text),
            ),
          ),
        Flexible(child: list),
      ],
    );
    // A long list keeps its height as the search narrows it, so the field
    // stays put under the thumb; a short one is only as tall as it is.
    return _searchable
        ? SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.88,
            child: body,
          )
        : body;
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {required this.first});

  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: first ? CardsSpace.sm : CardsSpace.lg,
        bottom: CardsSpace.xs,
      ),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// One country in the sheet: its flag, its name, and a tick on the one
/// chosen. One sold out is greyed and cannot be chosen.
class CountryRow extends StatelessWidget {
  const CountryRow({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final CountryOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Pressable(
        scale: 0.99,
        onTap: option.available ? onTap : null,
        semanticLabel: option.name,
        child: Opacity(
          opacity: option.available ? 1 : 0.45,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              horizontal: CardsSpace.md,
              vertical: CardsSpace.sm,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? theme.colorScheme.primary.withValues(alpha: 0.10)
                  : null,
              borderRadius: BorderRadius.circular(CardsRadii.field),
            ),
            child: Row(
              children: [
                CountryFlag(
                  flag: option.flag,
                  width: 30,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: CardsSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        option.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: selected ? FontWeight.w700 : null,
                        ),
                      ),
                      if (!option.available)
                        Text(
                          l10n.unavailableNow,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    color: theme.colorScheme.primary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
