// «بطاقات Visa»: the customer's virtual cards, the chosen one's balance,
// its four actions and its activity. Built as «حسابي» is: a large title,
// `Grouped` rows, the credit card's teal, the glass bar. Dev only, safe to
// delete.

import 'package:flutter/material.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../src/design/cards_layout.dart';
import '../../src/design/cards_tokens.dart';
import '../../src/shared/glass_bar.dart';
import '../../src/shared/grouped.dart';
import '../../src/shared/haptics.dart';
import '../../src/shared/pill.dart';
import '../../src/shared/pressable.dart';
import '../../src/shared/section_header.dart';
import '../../src/shared/side_back.dart';
import 'vcard_activity.dart';
import 'vcard_face.dart';
import 'vcard_fixtures.dart';
import 'vcard_load_sheet.dart';
import 'vcard_models.dart';
import 'vcard_secret_sheets.dart';

class VcardWalletPage extends StatefulWidget {
  const VcardWalletPage({
    super.key,
    this.cards = vcardCards,
    this.initialCard = 0,
  });

  final List<VirtualCard> cards;
  final int initialCard;

  @override
  State<VcardWalletPage> createState() => _VcardWalletPageState();
}

class _VcardWalletPageState extends State<VcardWalletPage> {
  late int _index = widget.initialCard;
  late final _pages = PageController(initialPage: widget.initialCard);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final empty = widget.cards.isEmpty;
    return SideBack(
      child: Scaffold(
        extendBodyBehindAppBar: GlassBar.extendsBody,
        appBar: GlassBar(
          title: const Text('بطاقات Visa'),
          actions: [
            if (!empty)
              SideAction(
                symbol: 'plus',
                icon: Icons.add_rounded,
                tooltip: 'بطاقة جديدة',
                onPressed: (_) => showVcardLoadSheet(context),
              ),
          ],
        ),
        body: Builder(
          builder: (context) => ListView(
            padding: CardsLayout.page(
              context,
              top: CardsSpace.sm,
              bottom: CardsSpace.xxl,
            ),
            children: empty ? const [_Intro()] : _cardBody(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _cardBody(BuildContext context) {
    final theme = Theme.of(context);
    final card = widget.cards[_index];
    final activity = vcardActivityOf(card);
    return [
      LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          height: constraints.maxWidth.clamp(0, 460) / VcardFace.ratio + 16,
          child: PageView(
            controller: _pages,
            onPageChanged: (index) {
              Haptics.select();
              setState(() => _index = index);
            },
            children: [
              for (final card in widget.cards)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: CardsSpace.xs,
                      ),
                      child: Pressable(
                        onTap: () => showVcardDetailsSheet(context, card),
                        child: VcardFace(card: card),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: CardsSpace.sm),
      _Dots(count: widget.cards.length, index: _index),
      const SizedBox(height: CardsSpace.lg),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الرصيد',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  '\$${card.balance.plain}',
                  textDirection: TextDirection.ltr,
                  style: PointyTypography.numeric(
                    theme.textTheme.headlineLarge!,
                  ).copyWith(fontSize: 34),
                ),
                Text(
                  '≈ ${card.balance.inDinars(vcardRate).toFixed2()} د.ل بسعر اليوم',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          card.frozen
              ? const Pill(
                  text: 'مجمّدة',
                  tone: PillTone.muted,
                  icon: Icons.ac_unit_rounded,
                )
              : const Pill(
                  text: 'نشطة',
                  tone: PillTone.success,
                  icon: Icons.check_rounded,
                ),
        ],
      ),
      const SizedBox(height: CardsSpace.xl),
      Row(
        children: [
          _Action(
            icon: Icons.add_rounded,
            label: 'شحن',
            primary: true,
            onTap: () => showVcardLoadSheet(context, card: card),
          ),
          _Action(
            icon: Icons.visibility_outlined,
            label: 'البيانات',
            onTap: card.frozen
                ? null
                : () => showVcardDetailsSheet(context, card),
          ),
          _Action(
            icon: card.frozen ? Icons.play_arrow_rounded : Icons.ac_unit,
            label: card.frozen ? 'تشغيل' : 'تجميد',
            onTap: () => Haptics.tap(),
          ),
          _Action(
            icon: Icons.more_horiz_rounded,
            label: 'المزيد',
            onTap: () => showVcardMoreSheet(context, card),
          ),
        ],
      ),
      const SizedBox(height: CardsSpace.xl),
      if (card.frozen) ...[
        _Note(
          icon: Icons.ac_unit_rounded,
          text:
              'البطاقة مجمّدة: تُرفض كل عمليات الشراء، ومحاولة الدفع بها '
              'تُحتسب رفضاً. أعد تشغيلها قبل أن تدفع.',
        ),
        const SizedBox(height: CardsSpace.xl),
      ] else if (card.declines > 0) ...[
        VcardDeclineNote(
          card: card,
          onTopUp: () => showVcardLoadSheet(context, card: card),
        ),
        const SizedBox(height: CardsSpace.xl),
      ],
      SectionHeader(
        title: 'العمليات',
        onSeeAll: () {},
        padding: EdgeInsets.zero,
      ),
      const SizedBox(height: CardsSpace.sm),
      VcardActivity(activity: activity, card: card),
    ];
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: CardsMotion.standard,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index ? scheme.primary : scheme.outline,
              borderRadius: BorderRadius.circular(CardsRadii.pill),
            ),
          ),
      ],
    );
  }
}

/// A round action under the card, as a bank app has them. Teal is kept for
/// the one primary action (CardsTheme's rule).
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final off = onTap == null;
    return Expanded(
      child: Pressable(
        onTap: onTap,
        semanticLabel: label,
        child: Opacity(
          opacity: off ? 0.4 : 1,
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: primary ? scheme.primary : scheme.surface,
                  shape: BoxShape.circle,
                  boxShadow: CardsShadows.raised,
                  border: primary
                      ? null
                      : Border.all(
                          color: scheme.outline.withValues(alpha: 0.6),
                          width: 0.8,
                        ),
                ),
                child: Icon(
                  icon,
                  color: primary ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
              const SizedBox(height: CardsSpace.sm),
              Text(label, style: theme.textTheme.labelMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(CardsSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(CardsRadii.tile),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: CardsSpace.sm),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

/// No card yet: what the card is for, why it is safe, and the one button.
class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: CardsSpace.lg),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Transform.rotate(
              angle: -0.06,
              child: const VcardFace(
                card: VirtualCard(
                  id: '',
                  nickname: 'Netflix',
                  last4: '0000',
                  expiry: '12/29',
                  status: VcardStatus.active,
                  balance: Usd(0),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: CardsSpace.xxl),
        Text(
          'بطاقة Visa للدفع عبر الإنترنت',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: CardsSpace.sm),
        Text(
          'اشترك في نتفليكس وسبوتيفاي، وادفع في أي متجر عالمي. '
          'اشحنها بالدينار من رصيدك أو من محفظتك، في دقيقة.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: CardsSpace.xl),
        Grouped(
          children: [
            for (final (icon, title, body) in const [
              (
                Icons.bolt_rounded,
                'تصدر فوراً',
                'بطاقة افتراضية برقمها ورمزها، جاهزة للاستعمال.',
              ),
              (
                Icons.notifications_active_outlined,
                'رمز التحقق يصلك بإشعار',
                'حين يطلب المتجر رمز التأكيد يظهر لك هنا وعلى شاشة القفل.',
              ),
              (
                Icons.ac_unit_rounded,
                'جمّدها متى شئت',
                'بلمسة واحدة، وتعيد تشغيلها حين تحتاجها.',
              ),
              (
                Icons.receipt_long_outlined,
                'كل عملية أمامك',
                'إشعار لكل دفعة، ومن أين، وسبب أي رفض.',
              ),
            ])
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: CardsSpace.lg,
                ),
                leading: Icon(icon, color: theme.colorScheme.primary),
                title: Text(title, style: theme.textTheme.titleSmall),
                subtitle: Text(body),
              ),
          ],
        ),
        const SizedBox(height: CardsSpace.xl),
        FilledButton(
          onPressed: () => showVcardLoadSheet(context),
          child: Text('أصدر بطاقتك · من ${vcardProduct.minInitialLoad.text}'),
        ),
      ],
    );
  }
}

// --- more ------------------------------------------------------------------------

Future<void> showVcardMoreSheet(BuildContext context, VirtualCard card) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => VcardMoreSheet(card: card),
    );

/// The rest of what ScarabPay lets a card do, and what the app adds on top.
class VcardMoreSheet extends StatelessWidget {
  const VcardMoreSheet({super.key, required this.card});

  final VirtualCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ListTile row(
      IconData icon,
      String title,
      String? subtitle, {
      Color? tint,
    }) => ListTile(
      onTap: () {},
      contentPadding: const EdgeInsets.symmetric(horizontal: CardsSpace.lg),
      leading: Icon(icon, color: tint),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(color: tint),
      ),
      subtitle: subtitle == null ? null : Text(subtitle),
    );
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
          Text(
            '${card.nickname} •••• ${card.last4}',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: CardsSpace.lg),
          Grouped(
            children: [
              row(
                Icons.wallet_outlined,
                'أضفها إلى Apple Pay أو Google Pay',
                'يصلك رمز التفعيل هنا، كرمز الشراء',
              ),
              row(
                Icons.notifications_outlined,
                'الإشعارات',
                'كل دفعة، كل رفض، ورصيد أقل من \$5',
              ),
              row(Icons.edit_outlined, 'تغيير الاسم', null),
            ],
          ),
          const SizedBox(height: CardsSpace.lg),
          Grouped(
            children: [
              row(
                Icons.south_west_rounded,
                'أعد الرصيد إلى رصيدك في التطبيق',
                'بالدينار بسعر اليوم، ويبقى \$1 على البطاقة',
              ),
              row(
                Icons.picture_as_pdf_outlined,
                'كشف حساب الشهر',
                'PDF بكل العمليات والرسوم',
              ),
            ],
          ),
          const SizedBox(height: CardsSpace.lg),
          Grouped(
            children: [
              row(
                Icons.report_gmailerrorred_outlined,
                'فُقدت أو سُرقت',
                'تُجمّد فوراً، ثم تُلغى',
                tint: theme.colorScheme.error,
              ),
              row(
                Icons.delete_outline_rounded,
                'إلغاء البطاقة',
                'نهائي. يعود رصيدها إليك بعد خصم رسوم الإلغاء',
                tint: theme.colorScheme.error,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
