// The two things only the cardholder may see, each for a short while:
// the card's number and CVV (ScarabPay's GET /cards/{card}/details), and the
// 3-D Secure code a shop asks for (the `card.activation_code` webhook, sent
// on as a notification). Neither is ever kept. Dev only, safe to delete.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../src/design/cards_logo.dart';
import '../../src/design/cards_tokens.dart';
import '../../src/shared/grouped.dart';
import '../../src/shared/haptics.dart';
import '../../src/shared/tilt_card.dart';
import 'vcard_face.dart';
import 'vcard_fixtures.dart';
import 'vcard_models.dart';

/// A countdown from [from], ticking each second; [builder] gets what is left.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.from, required this.builder});

  final Duration from;
  final Widget Function(BuildContext context, Duration left) builder;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late Duration _left = widget.from;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left > Duration.zero) {
        setState(() => _left -= const Duration(seconds: 1));
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _left);
}

String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

void _copy(BuildContext context, String text, String what) {
  Clipboard.setData(ClipboardData(text: text));
  Haptics.success();
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('نُسخ $what')));
}

// --- the card's details ------------------------------------------------------

Future<void> showVcardDetailsSheet(BuildContext context, VirtualCard card) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => VcardDetailsSheet(card: card),
    );

/// The number, expiry and CVV, after Face ID, for a minute. Each row copies.
class VcardDetailsSheet extends StatelessWidget {
  const VcardDetailsSheet({super.key, required this.card});

  final VirtualCard card;

  static const _secrets = (pan: '4242  4242  4242  4821', cvv: '317');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          Text('بيانات البطاقة', style: theme.textTheme.headlineSmall),
          const SizedBox(height: CardsSpace.lg),
          TiltCard(
            radius: CardsRadii.card,
            child: VcardFace(card: card, secrets: _secrets),
          ),
          const SizedBox(height: CardsSpace.lg),
          _Countdown(
            from: const Duration(seconds: 58),
            builder: (context, left) => Row(
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    value: left.inSeconds / 60,
                    strokeWidth: 2.5,
                  ),
                ),
                const SizedBox(width: CardsSpace.sm),
                Text(
                  'تُخفى البيانات خلال ${left.inSeconds} ثانية',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: CardsSpace.lg),
          Grouped(
            children: [
              _CopyRow(
                label: 'رقم البطاقة',
                value: _secrets.pan,
                onCopy: () => _copy(
                  context,
                  _secrets.pan.replaceAll(' ', ''),
                  'رقم البطاقة',
                ),
              ),
              _CopyRow(
                label: 'تاريخ الانتهاء',
                value: card.expiry,
                onCopy: () => _copy(context, card.expiry, 'تاريخ الانتهاء'),
              ),
              _CopyRow(
                label: 'رمز الأمان CVV',
                value: _secrets.cvv,
                onCopy: () => _copy(context, _secrets.cvv, 'رمز الأمان'),
              ),
              _CopyRow(
                label: 'الاسم على البطاقة',
                value: card.nickname,
                onCopy: () => _copy(context, card.nickname, 'الاسم'),
              ),
            ],
          ),
          const SizedBox(height: CardsSpace.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: CardsSpace.sm),
              Expanded(
                child: Text(
                  'لا نحفظ رقم بطاقتك على هذا الجهاز ولا عندنا. '
                  'يُطلب من الشبكة كل مرة تفتحه، ويُخفى بعد دقيقة.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      onTap: onCopy,
      contentPadding: const EdgeInsetsDirectional.only(
        start: CardsSpace.lg,
        end: CardsSpace.sm,
      ),
      title: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      subtitle: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          value,
          textDirection: TextDirection.ltr,
          style: PointyTypography.numeric(theme.textTheme.titleMedium!)
              .copyWith(color: theme.colorScheme.onSurface),
        ),
      ),
      trailing: IconButton(
        tooltip: 'نسخ',
        onPressed: onCopy,
        icon: const Icon(Icons.copy_rounded),
      ),
    );
  }
}

// --- the 3-D Secure code -------------------------------------------------------

Future<void> showVcardCodeSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const VcardCodeSheet(),
    );

/// What the shop's 3-D Secure page asks for: the code, large, what it pays
/// and where, how long it lasts, and the way out if the customer did not
/// start this payment.
class VcardCodeSheet extends StatelessWidget {
  const VcardCodeSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const code = vcardCode;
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
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.shield_outlined,
                color: scheme.onPrimaryContainer,
                size: 28,
              ),
            ),
          ),
          const SizedBox(height: CardsSpace.md),
          Text(
            'رمز تأكيد الشراء',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: CardsSpace.xs),
          Text(
            '${code.merchant} يطلب تأكيد دفع ${code.amount.text} '
            'من بطاقتك •••• ${code.last4}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: CardsSpace.xl),
          Material(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(CardsRadii.tile),
            child: InkWell(
              borderRadius: BorderRadius.circular(CardsRadii.tile),
              onTap: () => _copy(context, code.code, 'الرمز'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: CardsSpace.xl),
                child: Text(
                  '${code.code.substring(0, 3)} ${code.code.substring(3)}',
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: PointyTypography.numeric(theme.textTheme.displaySmall!)
                      .copyWith(fontWeight: FontWeight.w700, letterSpacing: 6),
                ),
              ),
            ),
          ),
          const SizedBox(height: CardsSpace.md),
          _Countdown(
            from: const Duration(minutes: 4, seconds: 32),
            builder: (context, left) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(CardsRadii.pill),
                  child: LinearProgressIndicator(
                    value: left.inSeconds / 300,
                    minHeight: 4,
                  ),
                ),
                const SizedBox(height: CardsSpace.xs),
                Text(
                  'ينتهي خلال ${_clock(left)}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: CardsSpace.xl),
          FilledButton.icon(
            onPressed: () => _copy(context, code.code, 'الرمز'),
            icon: const Icon(Icons.copy_rounded),
            label: const Text('انسخ الرمز'),
          ),
          const SizedBox(height: CardsSpace.sm),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Haptics.warning(),
            icon: const Icon(Icons.ac_unit_rounded),
            label: const Text('لم أطلب هذا الدفع: جمّد البطاقة'),
          ),
          const SizedBox(height: CardsSpace.md),
          Text(
            'لا تعطِ هذا الرمز لأحد، ولا لفريق الدعم. نحن لا نطلبه منك أبداً.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The same code as a phone's lock screen shows it: the web build's push
/// (Firebase Cloud Messaging for the web, through the page's service
/// worker), arriving while the customer is on the shop's page.
class VcardLockScreen extends StatelessWidget {
  const VcardLockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const code = vcardCode;
    const white = Colors.white;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B3B36), Color(0xFF101828)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: CardsSpace.md),
            child: Column(
              children: [
                const SizedBox(height: CardsSpace.xl),
                Text(
                  'الأربعاء ٢ ديسمبر',
                  style: theme.textTheme.titleMedium?.copyWith(color: white),
                ),
                Text(
                  '9:41',
                  textDirection: TextDirection.ltr,
                  style: PointyTypography.numeric(theme.textTheme.displayLarge!)
                      .copyWith(
                        color: white,
                        fontSize: 84,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(CardsSpace.md),
                  decoration: BoxDecoration(
                    color: const Color(0xE6F5F5F4),
                    borderRadius: BorderRadius.circular(CardsRadii.card),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: const ColoredBox(
                          color: PointyColors.primary,
                          child: Padding(
                            padding: EdgeInsets.all(5),
                            child: CardsLogo(size: 28),
                          ),
                        ),
                      ),
                      const SizedBox(width: CardsSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'دفتر كروت',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(color: PointyColors.ink),
                                  ),
                                ),
                                Text(
                                  'الآن',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: PointyColors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              'رمز تأكيد الشراء: ${code.code}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: PointyColors.ink,
                              ),
                            ),
                            Text(
                              '${code.merchant} · ${code.amount.text} · '
                              'البطاقة •••• ${code.last4}. '
                              'لم تطلبه؟ اضغط لتجميد البطاقة.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: PointyColors.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: CardsSpace.huge * 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
