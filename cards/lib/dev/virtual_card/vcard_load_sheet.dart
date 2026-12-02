// Loading dollars onto a card: a new card (ScarabPay's issue) or a top-up
// (recharge). One sheet for both: the amount in dollars, the fee, and the
// total in dinars at today's rate, paid through the app's own checkout
// (credit first, then Sadad, Moamalat, the wallets). Dev only, safe to
// delete.

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../src/core/money.dart';
import '../../src/design/cards_tokens.dart';
import '../../src/shared/grouped.dart';
import '../../src/shared/haptics.dart';
import '../concept_parts.dart';
import 'vcard_face.dart';
import 'vcard_fixtures.dart';
import 'vcard_models.dart';

String _dinars(Money m) => '${m.toFixed2()} د.ل';

Future<void> showVcardLoadSheet(BuildContext context, {VirtualCard? card}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => VcardLoadSheet(card: card),
    );

/// [card] null issues a new card; otherwise it tops [card] up.
class VcardLoadSheet extends StatefulWidget {
  const VcardLoadSheet({super.key, this.card});

  final VirtualCard? card;

  @override
  State<VcardLoadSheet> createState() => _VcardLoadSheetState();
}

class _VcardLoadSheetState extends State<VcardLoadSheet> {
  late final bool _issue = widget.card == null;
  late final List<Usd> _amounts = _issue
      ? const [Usd(1000), Usd(2500), Usd(5000), Usd(10000)]
      : const [Usd(500), Usd(1000), Usd(2000), Usd(5000)];
  late Usd _amount = _amounts[1];
  final _name = TextEditingController(text: 'Shopping');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fee = _issue
        ? vcardProduct.issueFee(_amount)
        : vcardProduct.rechargeFee(_amount);
    final total = Usd(_amount.cents + fee.cents);
    final card = widget.card;
    return Scaffold(
      backgroundColor: Colors.transparent,
      bottomNavigationBar: ConceptActionBar(
        amount: _dinars(total.inDinars(vcardRate)),
        note: 'يشمل ${fee.text} رسوم',
        action: 'ادفع',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          CardsSpace.gutter,
          CardsSpace.md,
          CardsSpace.gutter,
          CardsSpace.xl,
        ),
        children: [
          Text(
            _issue ? 'بطاقة Visa جديدة' : 'شحن البطاقة',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: CardsSpace.lg),
          if (_issue) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: ListenableBuilder(
                  listenable: _name,
                  builder: (context, _) => VcardFace(
                    card: VirtualCard(
                      id: '',
                      nickname: _name.text.isEmpty ? 'My card' : _name.text,
                      last4: '••••',
                      expiry: '••/••',
                      status: VcardStatus.active,
                      balance: _amount,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: CardsSpace.xl),
            TextField(
              controller: _name,
              maxLength: 50,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'اسم البطاقة',
                helperText: 'بحروف لاتينية، لتميّز بطاقاتك: Netflix، Shopping…',
                counterText: '',
              ),
            ),
            const SizedBox(height: CardsSpace.lg),
          ] else
            Grouped(
              children: [
                ConceptLine(
                  label: '${card!.nickname} •••• ${card.last4}',
                  value: 'الرصيد ${card.balance.text}',
                ),
              ],
            ),
          if (!_issue) const SizedBox(height: CardsSpace.lg),
          Text(
            _issue ? 'الرصيد الأول على البطاقة' : 'المبلغ',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: CardsSpace.sm),
          Wrap(
            spacing: CardsSpace.sm,
            runSpacing: CardsSpace.sm,
            children: [
              for (final amount in _amounts)
                ChoiceChip(
                  label: Text(
                    '\$${amount.cents ~/ 100}',
                    style: PointyTypography.numeric(
                      theme.textTheme.labelLarge!,
                    ),
                  ),
                  selected: amount == _amount,
                  onSelected: (_) {
                    Haptics.select();
                    setState(() => _amount = amount);
                  },
                ),
              ActionChip(
                avatar: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('مبلغ آخر'),
                onPressed: () {},
              ),
            ],
          ),
          const SizedBox(height: CardsSpace.xl),
          Grouped(
            title: 'الملخص',
            children: [
              ConceptLine(
                label: _issue ? 'الرصيد على البطاقة' : 'يُضاف إلى البطاقة',
                value: _amount.text,
              ),
              ConceptLine(
                label: _issue ? 'رسوم الإصدار' : 'رسوم الشحن',
                value: fee.text,
              ),
              if (!_issue)
                ConceptLine(
                  label: 'الرصيد بعد الشحن',
                  value: Usd(card!.balance.cents + _amount.cents).text,
                ),
              ConceptLine(
                label: 'المطلوب دفعه',
                value: _dinars(total.inDinars(vcardRate)),
                bold: true,
              ),
            ],
          ),
          const SizedBox(height: CardsSpace.md),
          Text(
            'سعر الدولار اليوم ${_dinars(Money(vcardRate))}، ويثبت عند الدفع. '
            '${_issue ? 'أقل رصيد أول ${vcardProduct.minInitialLoad.text}.' : 'أقل شحنة ${vcardProduct.minRecharge.text}.'} '
            'إن تعذّر ${_issue ? 'الإصدار' : 'الشحن'} يعود المبلغ كاملاً إلى رصيدك.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
