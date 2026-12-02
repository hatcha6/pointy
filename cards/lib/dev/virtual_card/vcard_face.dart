// The virtual Visa card's face, in the credit card's teal (`_CreditHero` on
// «حسابي») so it reads as the app's own card. Dev only, safe to delete.

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../src/design/cards_logo.dart';
import '../../src/design/cards_tokens.dart';
import 'vcard_models.dart';

/// Shown once the customer asked to see the card: never kept anywhere.
typedef VcardSecrets = ({String pan, String cvv});

/// A card at a bank card's proportions. Masked by default; [secrets] shows
/// the full number and CVV. A frozen card turns slate, with a snowflake.
class VcardFace extends StatelessWidget {
  const VcardFace({super.key, required this.card, this.secrets});

  final VirtualCard card;
  final VcardSecrets? secrets;

  static const double ratio = 1.586;

  @override
  Widget build(BuildContext context) {
    final frozen = card.frozen;
    final colors = frozen
        ? const [Color(0xFF64748B), Color(0xFF334155)]
        : const [PointyColors.primary, PointyColors.primaryDark];
    const white = Colors.white;
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall!.copyWith(color: Colors.white70);
    return AspectRatio(
      aspectRatio: ratio,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CardsRadii.card),
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: colors,
          ),
          boxShadow: CardsShadows.hero,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // The credit card's two soft rings.
            PositionedDirectional(
              end: -40,
              top: -60,
              child: _Ring(size: 200, alpha: 0.07),
            ),
            PositionedDirectional(
              start: -30,
              bottom: -80,
              child: _Ring(size: 180, alpha: 0.05),
            ),
            if (frozen)
              const Center(
                child: Icon(
                  Icons.ac_unit_rounded,
                  size: 96,
                  color: Color(0x33FFFFFF),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(CardsSpace.lg + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CardsLogo(size: 26),
                      const SizedBox(width: CardsSpace.sm),
                      Text(
                        card.nickname,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(frozen ? 'مجمّدة' : 'افتراضية', style: small),
                    ],
                  ),
                  const Spacer(),
                  // A card's number reads left to right in any language.
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            secrets?.pan ?? '••••  ••••  ••••  ${card.last4}',
                            style: PointyTypography.numeric(
                              theme.textTheme.titleLarge!,
                            ).copyWith(color: white, letterSpacing: 1.6),
                          ),
                        ),
                        const SizedBox(height: CardsSpace.sm),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _Field(label: 'EXP', value: card.expiry),
                            const SizedBox(width: CardsSpace.xl),
                            _Field(label: 'CVV', value: secrets?.cvv ?? '•••'),
                            const Spacer(),
                            const _VisaWord(),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.size, required this.alpha});

  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withValues(alpha: alpha),
    ),
  );
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: Colors.white60,
            fontSize: 9,
            letterSpacing: 1,
          ),
        ),
        Text(
          value,
          style: PointyTypography.numeric(theme.textTheme.titleSmall!)
              .copyWith(color: Colors.white),
        ),
      ],
    );
  }
}

/// The network's name as a word, not its trademark logo: the real build
/// takes the mark from Visa's brand centre.
class _VisaWord extends StatelessWidget {
  const _VisaWord();

  @override
  Widget build(BuildContext context) => const Text(
    'VISA',
    style: TextStyle(
      color: Colors.white,
      fontSize: 24,
      fontWeight: FontWeight.w900,
      fontStyle: FontStyle.italic,
      letterSpacing: 1,
      height: 1,
    ),
  );
}
