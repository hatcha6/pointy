import 'package:flutter/material.dart';

import '../../design/cards_tokens.dart';
import '../../shared/art_image.dart';
import '../../shared/cards_scope.dart';
import '../../shared/pressable.dart';

/// A country's flag as the shelf serves it, or a globe when it has none.
class CountryFlag extends StatelessWidget {
  const CountryFlag({
    super.key,
    required this.flag,
    this.width = 22,
    this.color,
  });

  /// An image reference, or empty.
  final String flag;
  final double width;

  /// The globe's colour, when there is no flag.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final height = width * 16 / 22;
    final globe = Icon(Icons.public_rounded, size: height + 2, color: color);
    if (flag.isEmpty) {
      return SizedBox(
        width: width,
        height: height,
        child: Center(child: globe),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(width > 30 ? 5 : 3),
      child: SizedBox(
        width: width,
        height: height,
        child: ArtImage(
          url: CardsScope.of(context).catalog.imageUrl(flag).toString(),
          fallback: globe,
        ),
      ),
    );
  }
}

/// One of a few to choose among (a country, a currency): the one chosen is
/// filled.
class ChoiceChipPill extends StatelessWidget {
  const ChoiceChipPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.leading,
  });

  final String label;
  final bool selected;

  /// Null when none of its cards is for sale: the chip is greyed out.
  final VoidCallback? onTap;

  /// What stands before the label, in the colour the chip writes in.
  final Widget Function(Color color) leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = selected
        ? theme.colorScheme.surface
        : theme.colorScheme.onSurface;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: AnimatedOpacity(
        duration: CardsMotion.fast,
        opacity: onTap == null ? 0.4 : 1,
        child: AnimatedContainer(
          duration: CardsMotion.fast,
          padding: const EdgeInsets.symmetric(
            horizontal: CardsSpace.lg,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.onSurface
                : theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(CardsRadii.pill),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.outline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading(ink),
              const SizedBox(width: CardsSpace.sm),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
