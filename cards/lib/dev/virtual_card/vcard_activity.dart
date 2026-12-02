// The card's activity: rows grouped by day, and one transaction's sheet.
// Built from the app's `Grouped` and `Pill`. Dev only, safe to delete.

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../src/design/cards_tokens.dart';
import '../../src/shared/grouped.dart';
import '../../src/shared/pill.dart';
import '../concept_parts.dart';
import 'vcard_models.dart';

/// The activity, a [Grouped] per day: «اليوم», «أمس», then the date.
class VcardActivity extends StatelessWidget {
  const VcardActivity({super.key, required this.activity, required this.card});

  final List<CardTxn> activity;
  final VirtualCard card;

  @override
  Widget build(BuildContext context) {
    final days = <String, List<CardTxn>>{};
    for (final txn in activity) {
      days.putIfAbsent(_dayLabel(txn.at), () => []).add(txn);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: day, value: txns) in days.entries) ...[
          Grouped(
            title: day,
            children: [
              for (final txn in txns)
                VcardTxnRow(
                  txn: txn,
                  onTap: () => showVcardTxnSheet(context, txn, card),
                ),
            ],
          ),
          const SizedBox(height: CardsSpace.lg),
        ],
      ],
    );
  }
}

class VcardTxnRow extends StatelessWidget {
  const VcardTxnRow({super.key, required this.txn, this.onTap});

  final CardTxn txn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final declined = txn.status == TxnStatus.declined;
    final subtitle = [
      _time(txn.at),
      if (txn.channel != null) _channel(txn.channel!),
    ].join(' · ');
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: CardsSpace.lg),
      leading: _TxnMark(txn: txn),
      title: Text(
        _title(txn),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall,
      ),
      subtitle: Row(
        children: [
          Flexible(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (txn.status == TxnStatus.pending) ...[
            const SizedBox(width: CardsSpace.sm),
            const Pill(text: 'قيد التنفيذ', tone: PillTone.warning),
          ],
          if (declined) ...[
            const SizedBox(width: CardsSpace.sm),
            const Pill(text: 'مرفوضة', tone: PillTone.danger),
          ],
        ],
      ),
      trailing: VcardAmount(txn: txn),
    );
  }
}

/// "− $15.49", "+ $50.00" in the credit's green, a declined one struck out.
class VcardAmount extends StatelessWidget {
  const VcardAmount({super.key, required this.txn, this.large = false});

  final CardTxn txn;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final declined = txn.status == TxnStatus.declined;
    final sign = txn.amount.cents == 0 ? '' : (txn.incoming ? '+ ' : '− ');
    final base = large
        ? theme.textTheme.headlineMedium!
        : theme.textTheme.titleSmall!;
    return Text(
      '$sign\$${txn.amount.plain}',
      textDirection: TextDirection.ltr,
      style: PointyTypography.numeric(base).copyWith(
        color: declined
            ? theme.colorScheme.onSurfaceVariant
            : (txn.incoming ? theme.colorScheme.tertiary : null),
        decoration: declined ? TextDecoration.lineThrough : null,
      ),
    );
  }
}

class _TxnMark extends StatelessWidget {
  const _TxnMark({required this.txn});

  final CardTxn txn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, background, foreground) = switch (txn.type) {
      TxnType.funding => (
        Icons.south_west_rounded,
        scheme.tertiary.withValues(alpha: 0.14),
        scheme.tertiary,
      ),
      TxnType.refund || TxnType.reversal => (
        Icons.undo_rounded,
        scheme.tertiary.withValues(alpha: 0.14),
        scheme.tertiary,
      ),
      TxnType.decline => (
        Icons.block_rounded,
        scheme.error.withValues(alpha: 0.12),
        scheme.error,
      ),
      TxnType.verification => (
        Icons.verified_user_outlined,
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      _ => (
        Icons.shopping_bag_outlined,
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
    };
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Icon(icon, size: 20, color: foreground),
    );
  }
}

String _title(CardTxn txn) => switch (txn.type) {
  TxnType.funding => 'شحن البطاقة',
  TxnType.withdrawal => 'سحب إلى رصيدك',
  TxnType.verification => 'تحقق من البطاقة · ${txn.merchant ?? ''}',
  TxnType.refund => 'استرداد · ${txn.merchant ?? ''}',
  _ => txn.merchant ?? 'عملية',
};

String _typeLabel(CardTxn txn) => switch (txn.type) {
  TxnType.authorization => 'حجز مبلغ',
  TxnType.capture => 'شراء',
  TxnType.refund => 'استرداد',
  TxnType.reversal => 'إلغاء حجز',
  TxnType.decline => 'شراء مرفوض',
  TxnType.verification => 'تحقق بقيمة صفر',
  TxnType.funding => 'شحن',
  TxnType.withdrawal => 'سحب',
};

String _channel(TxnChannel channel) => switch (channel) {
  TxnChannel.online => 'عبر الإنترنت',
  TxnChannel.pos => 'في المتجر',
  TxnChannel.atm => 'صراف آلي',
};

String _time(DateTime at) =>
    '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

String _dayLabel(DateTime at) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final days = today.difference(day).inDays;
  return switch (days) {
    0 => 'اليوم',
    1 => 'أمس',
    _ => '${at.day} ${_months[at.month - 1]}',
  };
}

const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// One transaction: the amount, where, and for a decline why, with what a
/// third decline would cost.
Future<void> showVcardTxnSheet(
  BuildContext context,
  CardTxn txn,
  VirtualCard card,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => VcardTxnSheet(txn: txn, card: card),
);

class VcardTxnSheet extends StatelessWidget {
  const VcardTxnSheet({super.key, required this.txn, required this.card});

  final CardTxn txn;
  final VirtualCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final declined = txn.status == TxnStatus.declined;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        CardsSpace.gutter,
        CardsSpace.md,
        CardsSpace.gutter,
        CardsSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _TxnMark(txn: txn)),
          const SizedBox(height: CardsSpace.md),
          Text(
            _title(txn),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: CardsSpace.xs),
          Center(child: VcardAmount(txn: txn, large: true)),
          const SizedBox(height: CardsSpace.sm),
          Center(
            child: switch (txn.status) {
              TxnStatus.completed => const Pill(
                text: 'مكتملة',
                tone: PillTone.success,
                icon: Icons.check_rounded,
              ),
              TxnStatus.pending => const Pill(
                text: 'قيد التنفيذ',
                tone: PillTone.warning,
              ),
              TxnStatus.declined => Pill(
                text: 'مرفوضة · ${declineInArabic(txn.declineReason)}',
                tone: PillTone.danger,
              ),
              TxnStatus.reversed => const Pill(
                text: 'أُلغيت',
                tone: PillTone.muted,
              ),
            },
          ),
          const SizedBox(height: CardsSpace.xl),
          Grouped(
            children: [
              ConceptLine(label: 'النوع', value: _typeLabel(txn)),
              ConceptLine(
                label: 'التاريخ',
                value: '${_dayLabel(txn.at)} · ${_time(txn.at)}',
              ),
              if (txn.channel != null)
                ConceptLine(label: 'القناة', value: _channel(txn.channel!)),
              ConceptLine(
                label: 'البطاقة',
                value: '${card.nickname} •••• ${card.last4}',
              ),
              ConceptLine(label: 'رقم العملية', value: txn.id),
            ],
          ),
          if (declined) ...[
            const SizedBox(height: CardsSpace.lg),
            VcardDeclineNote(card: card),
          ],
          const SizedBox(height: CardsSpace.lg),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.flag_outlined),
            label: const Text('الإبلاغ عن مشكلة في العملية'),
          ),
        ],
      ),
    );
  }
}

/// ScarabPay's decline rule, said plainly: the third decline for a short
/// balance, an abandoned hold or a frozen card ends the card. Amber, not red:
/// nothing is lost yet.
class VcardDeclineNote extends StatelessWidget {
  const VcardDeclineNote({super.key, required this.card, this.onTopUp});

  final VirtualCard card;
  final VoidCallback? onTopUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(CardsSpace.lg),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(CardsRadii.tile),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: CardsSpace.sm),
              Expanded(
                child: Text(
                  'رفض ${card.declines} من ${VirtualCard.declineLimit}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: CardsSpace.xs),
          Text(
            'اشحن البطاقة قبل كل شراء. عند الرفض الثالث بسبب نقص الرصيد '
            'تُلغى البطاقة ويعود رصيدها إليك بعد خصم رسوم الإلغاء.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
          if (onTopUp != null) ...[
            const SizedBox(height: CardsSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: onTopUp,
                child: const Text('اشحن الآن'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
