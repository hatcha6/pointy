// Pieces the dev-only design concepts share (the bundle, the virtual Visa
// card). Safe to delete with them: never imported by lib/main.dart.

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../src/design/cards_tokens.dart';
import '../src/shared/haptics.dart';

/// One line of a price summary in a [Grouped]: what it is, and the amount.
class ConceptLine extends StatelessWidget {
  const ConceptLine({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        (bold ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)
            ?.copyWith(color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: CardsSpace.lg,
        vertical: CardsSpace.md,
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: PointyTypography.numeric(style!),
          ),
        ],
      ),
    );
  }
}

/// The frosted bar under the thumb, as a brand page's: the amount, a line
/// under it, and the one button.
class ConceptActionBar extends StatelessWidget {
  const ConceptActionBar({
    super.key,
    required this.amount,
    required this.action,
    this.note,
    this.struck = false,
  });

  final String amount;
  final String action;
  final String? note;

  /// The note is the price it replaces, struck through.
  final bool struck;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface.withValues(alpha: 0.86),
            border: Border(
              top: BorderSide(color: theme.colorScheme.outline, width: 0.8),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                CardsSpace.gutter,
                CardsSpace.md,
                CardsSpace.gutter,
                CardsSpace.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          amount,
                          style: PointyTypography.numeric(
                            theme.textTheme.titleLarge!,
                          ),
                        ),
                        if (note != null)
                          Text(
                            note!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              decoration: struck
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 148,
                    child: FilledButton(
                      onPressed: () => Haptics.tap(),
                      child: Text(action),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
