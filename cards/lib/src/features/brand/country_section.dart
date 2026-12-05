import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/pressable.dart';
import 'choice_chip.dart';
import 'country_choice.dart';
import 'country_sheet.dart';

/// «الدولة أو المنطقة» on a brand's page. A few countries are chips to tap;
/// more are the chosen one, a few quick picks, and a sheet with all of them
/// to search, so the buyer never scans a wall of flags.
class CountrySection extends StatelessWidget {
  const CountrySection({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  /// In the shelf's order.
  final List<CountryOption> options;
  final String? selected;
  final ValueChanged<String> onSelect;

  Future<void> _openSheet(BuildContext context) async {
    final code = await showCountrySheet(
      context,
      options: options,
      selected: selected,
      recent: CardsScope.of(context).recentCountries.recent,
    );
    if (code != null && code != selected) {
      onSelect(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final title = Text(l10n.chooseCountry, style: theme.textTheme.titleLarge);
    if (options.length <= kInlineCountryLimit) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: CardsSpace.md),
          Wrap(
            spacing: CardsSpace.sm,
            runSpacing: CardsSpace.sm,
            children: [for (final option in options) _chip(option, theme)],
          ),
        ],
      );
    }
    final current = options.where((o) => o.code == selected).firstOrNull;
    final quick = quickCountries(
      options,
      selected: selected,
      recent: CardsScope.of(context).recentCountries.recent,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        const SizedBox(height: CardsSpace.md),
        if (current != null)
          _ChosenCountry(option: current, onTap: () => _openSheet(context)),
        if (quick.isNotEmpty) ...[
          const SizedBox(height: CardsSpace.lg),
          Text(
            l10n.countryMostChosen,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: CardsSpace.sm),
          // One row: a chip that does not fit scrolls on, rather than
          // wrapping alone under the rest.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final (index, option) in quick.indexed) ...[
                  if (index > 0) const SizedBox(width: CardsSpace.sm),
                  _chip(option, theme),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: CardsSpace.md),
        _ShowAll(count: options.length, onTap: () => _openSheet(context)),
      ],
    );
  }

  Widget _chip(CountryOption option, ThemeData theme) => ChoiceChipPill(
    label: option.name,
    selected: option.code == selected,
    onTap: option.available ? () => onSelect(option.code) : null,
    leading: (color) => CountryFlag(flag: option.flag, color: color),
  );
}

/// The country chosen, large, with «تغيير» to open the sheet.
class _ChosenCountry extends StatelessWidget {
  const _ChosenCountry({required this.option, required this.onTap});

  final CountryOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final teal = theme.colorScheme.primary;
    return Pressable(
      scale: 0.99,
      onTap: onTap,
      semanticLabel: '${option.name}، ${l10n.countryChange}',
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: CardsSpace.lg,
          vertical: CardsSpace.md,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(CardsRadii.tile),
          border: Border.all(color: teal.withValues(alpha: 0.7), width: 1.4),
        ),
        child: Row(
          children: [
            CountryFlag(
              flag: option.flag,
              width: 44,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    l10n.countrySelected,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 1,
              height: 36,
              margin: const EdgeInsets.symmetric(horizontal: CardsSpace.md),
              color: theme.colorScheme.outline,
            ),
            Text(
              l10n.countryChange,
              style: theme.textTheme.labelLarge?.copyWith(color: teal),
            ),
            Icon(Icons.chevron_right_rounded, color: teal),
          ],
        ),
      ),
    );
  }
}

/// «عرض جميع الدول (n)»: a quiet capsule, so teal stays on what is chosen.
class _ShowAll extends StatelessWidget {
  const _ShowAll({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final label = l10n.countryShowAll(count);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CardsRadii.pill),
          border: Border.all(color: theme.colorScheme.outline),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.public_rounded,
              size: 20,
              color: theme.colorScheme.onSurface,
            ),
            const SizedBox(width: CardsSpace.sm),
            Text(label, style: theme.textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}
