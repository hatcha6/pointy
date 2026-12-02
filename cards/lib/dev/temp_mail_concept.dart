// A design concept for «بريد مؤقت»: a throwaway address made in a tap,
// whose messages (an activation code above all) arrive in the app. Dev only,
// safe to delete: reached from lib/dev/temp_mail_preview.dart, never imported
// by lib/main.dart, so it does not ship. Its words are the concept's, not yet
// in the localization files, and its inbox is scripted: nothing talks to
// mail.tm. Built from the app's own pieces (the glass bar, Grouped, Pill,
// EmptyState, BusyButton, the shelf and its tab bar) so it reads as the app.
//
// Not a product decision: mail.tm's terms forbid a paid wrapper and ask for
// a visible link back, which this concept shows. A sale needs our own domain.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../l10n/generated/app_localizations.dart';
import '../src/data/models/catalog.dart';
import '../src/design/cards_layout.dart';
import '../src/design/cards_logo.dart';
import '../src/design/cards_tokens.dart';
import '../src/features/home/brand_shelf.dart';
import '../src/features/shell/cards_tab_bar.dart';
import '../src/shared/empty_state.dart';
import '../src/shared/glass_bar.dart';
import '../src/shared/grouped.dart';
import '../src/shared/haptics.dart';
import '../src/shared/micro.dart';
import '../src/shared/pill.dart';
import '../src/shared/pressable.dart';
import '../src/shared/section_header.dart';
import '../src/shared/side_back.dart';
import '../src/shared/skeleton.dart';
import 'cards_fixtures.dart';

// --- the inbox ---------------------------------------------------------------

/// One message in the box.
class TempMessage {
  const TempMessage({
    required this.sender,
    required this.from,
    required this.subject,
    required this.body,
    required this.at,
    this.link,
    this.read = false,
  });

  final String sender;
  final String from;
  final String subject;
  final String body;
  final DateTime at;
  final String? link;
  final bool read;

  /// The activation code, when the message carries one: what most people
  /// open a temporary box for, so it is lifted out of the text.
  String? get code =>
      RegExp(r'(?<!\d)\d{4,8}(?!\d)').firstMatch('$subject $body')?.group(0);

  TempMessage opened() => TempMessage(
    sender: sender,
    from: from,
    subject: subject,
    body: body,
    at: at,
    link: link,
    read: true,
  );
}

enum TempMailStage { none, creating, live, expired }

/// The box as a screen sees it. Scripted: an address is "made" after a
/// moment, and the code a site sends lands a few seconds later.
class TempInbox extends ChangeNotifier {
  TempInbox({
    this.stage = TempMailStage.none,
    List<TempMessage> messages = const [],
    this.script = true,
  }) : messages = [...messages] {
    if (stage == TempMailStage.live) {
      expiresAt = DateTime.now().add(const Duration(minutes: 52));
      _arrive();
    }
  }

  TempMailStage stage;
  final List<TempMessage> messages;

  /// Whether a code arrives on its own while the box is open.
  final bool script;
  String address = 'noor.k7x2@dcpa.net';
  DateTime? expiresAt;
  Timer? _next;

  Duration get left {
    final at = expiresAt;
    return at == null ? Duration.zero : at.difference(DateTime.now());
  }

  Future<void> create() async {
    stage = TempMailStage.creating;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    address = 'noor.${DateTime.now().millisecond}x@dcpa.net';
    expiresAt = DateTime.now().add(const Duration(hours: 1));
    messages.clear();
    stage = TempMailStage.live;
    Haptics.success();
    notifyListeners();
    _arrive();
  }

  void _arrive() {
    if (!script || messages.isNotEmpty) {
      return;
    }
    _next?.cancel();
    _next = Timer(const Duration(seconds: 6), () {
      messages.insert(0, _instagram(DateTime.now()));
      Haptics.success();
      notifyListeners();
    });
  }

  void open(TempMessage message) {
    final i = messages.indexOf(message);
    if (i >= 0 && !message.read) {
      messages[i] = message.opened();
      notifyListeners();
    }
  }

  void delete() {
    _next?.cancel();
    messages.clear();
    expiresAt = null;
    stage = TempMailStage.expired;
    notifyListeners();
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }
}

TempMessage _instagram(DateTime at) => TempMessage(
  sender: 'Instagram',
  from: 'security@mail.instagram.com',
  subject: '482913 هو رمز تأكيد Instagram',
  body:
      'مرحباً،\n\nأدخل هذا الرمز لتأكيد بريدك الإلكتروني: 482913\n\n'
      'إذا لم تطلب هذا الرمز، يمكنك تجاهل هذه الرسالة.',
  at: at,
);

/// A box someone has used for a while.
List<TempMessage> sampleMessages() {
  final now = DateTime.now();
  return [
    _instagram(now.subtract(const Duration(minutes: 1))),
    TempMessage(
      sender: 'Discord',
      from: 'noreply@discord.com',
      subject: 'تحقّق من عنوان بريدك الإلكتروني',
      body:
          'شكراً لتسجيلك في Discord! اضغط الزر أدناه للتحقق من بريدك '
          'الإلكتروني وتفعيل حسابك.',
      link: 'https://click.discord.com/verify',
      at: now.subtract(const Duration(minutes: 9)),
      read: true,
    ),
    TempMessage(
      sender: 'Canva',
      from: 'start@engage.canva.com',
      subject: 'رمز الدخول إلى Canva: 7351',
      body: 'استخدم الرمز 7351 لتسجيل الدخول. ينتهي خلال 10 دقائق.',
      at: now.subtract(const Duration(minutes: 23)),
      read: true,
    ),
  ];
}

String _ago(DateTime at) {
  final minutes = DateTime.now().difference(at).inMinutes;
  return switch (minutes) {
    < 1 => 'الآن',
    1 => 'منذ دقيقة',
    2 => 'منذ دقيقتين',
    < 11 => 'منذ $minutes دقائق',
    _ => 'منذ $minutes دقيقة',
  };
}

String _left(Duration left) {
  final minutes = left.inMinutes.clamp(0, 600);
  return minutes <= 1 ? 'ينتهي خلال دقيقة' : 'يبقى $minutes دقيقة';
}

/// An address or a code, left to right in any language.
class _Ltr extends StatelessWidget {
  const _Ltr(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    ),
  );
}

/// Copies [text] and turns its mark into a tick for a moment.
class _CopyButton extends StatefulWidget {
  const _CopyButton({
    required this.text,
    required this.label,
    this.onDeep = false,
    this.big = false,
  });

  final String text;
  final String label;
  final bool onDeep;
  final bool big;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _done = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.text));
    Haptics.success();
    setState(() => _done = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _done = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mark = MarkSwitcher(
      child: Icon(
        _done ? Icons.check_rounded : Icons.copy_rounded,
        key: ValueKey(_done),
        size: 18,
      ),
    );
    final label = Text(_done ? 'تم النسخ' : widget.label);
    if (widget.onDeep) {
      return FilledButton.icon(
        onPressed: _copy,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: _mailDeep[1],
          minimumSize: const Size(0, 44),
        ),
        icon: mark,
        label: label,
      );
    }
    return SizedBox(
      width: widget.big ? double.infinity : null,
      child: FilledButton.icon(onPressed: _copy, icon: mark, label: label),
    );
  }
}

/// The deep indigo every mail surface is painted on.
const _mailDeep = [Color(0xFF4F46E5), Color(0xFF3730A3), Color(0xFF1E1B4B)];
const _amber = Color(0xFFF7C777);

// --- the door on the shelf ---------------------------------------------------

/// The shelf's banner for the box, cut like the eSIM one: kicker, title, a
/// line, and a white action on the deep colour.
class TempMailEntry extends StatelessWidget {
  const TempMailEntry({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CardsSpace.gutter,
        CardsSpace.xl,
        CardsSpace.gutter,
        0,
      ),
      child: Pressable(
        semanticLabel: 'بريد مؤقت',
        onTap: onTap,
        child: Container(
          clipBehavior: Clip.antiAlias,
          constraints: const BoxConstraints(minHeight: 168),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(CardsRadii.card),
            boxShadow: CardsShadows.hero,
            gradient: const LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: _mailDeep,
              stops: [0, 0.55, 1],
            ),
          ),
          child: Stack(
            children: [
              const PositionedDirectional(
                end: -18,
                top: 18,
                bottom: 18,
                width: 150,
                child: ExcludeSemantics(child: _EnvelopeArt()),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  CardsSpace.lg + CardsSpace.xs,
                  CardsSpace.lg + CardsSpace.xs,
                  136,
                  CardsSpace.lg + CardsSpace.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: CardsSpace.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'جديد',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: _amber,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Pill(
                          text: 'مجاناً',
                          tone: PillTone.promo,
                          icon: Icons.auto_awesome_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: CardsSpace.xs),
                    Text(
                      'بريد مؤقت لرموز التفعيل',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: CardsSpace.xs),
                    Text(
                      'عنوان جاهز في ثانية، يصلك عليه الرمز هنا ويُحذف بعد ساعة.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                    const SizedBox(height: CardsSpace.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: CardsSpace.md + 2,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(CardsRadii.pill),
                      ),
                      child: Text(
                        'افتح البريد',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: _mailDeep[1],
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An envelope with a code slip rising out of it.
class _EnvelopeArt extends StatelessWidget {
  const _EnvelopeArt();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Transform.rotate(
          angle: -0.12,
          child: Container(
            width: 96,
            height: 46,
            margin: const EdgeInsets.only(bottom: 54),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: CardsShadows.art,
            ),
            child: _Ltr(
              '482 913',
              style: PointyTypography.numeric(
                Theme.of(context).textTheme.titleMedium!,
              ).copyWith(color: _mailDeep[1], fontWeight: FontWeight.w800),
            ),
          ),
        ),
        Transform.rotate(
          angle: 0.08,
          child: Container(
            width: 112,
            height: 76,
            margin: const EdgeInsets.only(top: 34),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.4)),
            ),
            child: const Icon(
              Icons.mark_email_unread_rounded,
              size: 40,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

/// The shelf as it opens, with the box's banner where the eSIM one stands:
/// the real title, the real shelves and the real tab bar.
class TempMailShelfConcept extends StatelessWidget {
  const TempMailShelfConcept({super.key, required this.inbox});

  final TempInbox inbox;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final brands = [
      for (final raw in (fixtureCatalog['brands'] as List))
        CardBrand.fromJson(raw as Map<String, dynamic>),
    ];
    final featured = brands.where((b) => b.featured).take(6).toList();
    final first = brands.first.category;
    return Scaffold(
      extendBody: true,
      body: ListView(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + CardsSpace.md,
          bottom: CardsSpace.huge * 2,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: CardsSpace.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: CardsLogo(size: 30, withName: true),
                ),
                const SizedBox(height: CardsSpace.xl),
                Text(l10n.homeTitle, style: theme.textTheme.headlineLarge),
                const SizedBox(height: CardsSpace.xs),
                Text(
                  l10n.homeTagline,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (featured.isNotEmpty) ...[
            SectionHeader(title: l10n.featuredTitle),
            BrandShelf(brands: featured),
          ],
          TempMailEntry(onTap: () => TempMailPage.open(context, inbox)),
          SectionHeader(
            title:
                [
                  for (final c in (fixtureCatalog['categories'] as List))
                    if ((c as Map)['key'] == first) c['name'] as String,
                ].firstOrNull ??
                first,
          ),
          BrandShelf(
            brands: brands.where((b) => b.category == first).toList(),
            scope: first,
          ),
        ],
      ),
      bottomNavigationBar: CardsTabBar(current: 0, onSelect: (_) {}),
    );
  }
}

// --- the box -----------------------------------------------------------------

/// The box's page: the address on top, the messages under it.
class TempMailPage extends StatelessWidget {
  const TempMailPage({super.key, required this.inbox});

  final TempInbox inbox;

  static Future<void> open(BuildContext context, TempInbox inbox) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => TempMailPage(inbox: inbox)),
      );

  Future<void> _confirmDelete(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف هذا العنوان؟'),
        content: const Text(
          'تُحذف الرسائل معه ولا يمكن استرجاعها. الحسابات التي سجّلتها به '
          'لن تصلك رسائلها بعد الآن.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (sure ?? false) {
      Haptics.warning();
      inbox.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final live = inbox.stage == TempMailStage.live;
        return SideBack(
          child: Scaffold(
            extendBodyBehindAppBar: GlassBar.extendsBody,
            appBar: GlassBar(
              title: const Text('البريد المؤقت'),
              actions: [
                if (live)
                  SideAction(
                    symbol: 'trash',
                    icon: Icons.delete_outline_rounded,
                    tooltip: 'حذف العنوان',
                    onPressed: (_) => _confirmDelete(context),
                  ),
              ],
            ),
            body: Builder(
              builder: (context) => switch (inbox.stage) {
                TempMailStage.none ||
                TempMailStage.creating => _Welcome(inbox: inbox),
                TempMailStage.expired => EmptyState(
                  icon: Icons.timer_off_rounded,
                  title: 'انتهى هذا العنوان',
                  body:
                      'حُذف العنوان ورسائله. أنشئ عنواناً جديداً متى احتجت '
                      'إلى رمز.',
                  actionLabel: 'عنوان جديد',
                  onAction: inbox.create,
                ),
                TempMailStage.live => _Box(inbox: inbox),
              },
            ),
          ),
        );
      },
    );
  }
}

/// The column every page of the box sits in: a phone's width, centred.
class _Column extends StatelessWidget {
  const _Column({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final top = GlassBar.extendsBody
        ? MediaQuery.paddingOf(context).top + kToolbarHeight
        : 0.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        CardsSpace.gutter,
        top + CardsSpace.md,
        CardsSpace.gutter,
        CardsSpace.huge,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: CardsLayout.readable),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

/// No address yet: what the box is for, what it is not for, and one button.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.inbox});

  final TempInbox inbox;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget perk(IconData icon, String title, String body) => ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title),
      subtitle: Text(body),
    );
    return _Column(
      children: [
        const SizedBox(height: CardsSpace.lg),
        const AspectRatio(aspectRatio: 2.2, child: _EnvelopeArtDisc()),
        const SizedBox(height: CardsSpace.xl),
        Text(
          'بريد مؤقت في ثانية',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: CardsSpace.sm),
        Text(
          'لموقع يطلب بريداً لا تريد أن تعطيه بريدك الحقيقي.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: CardsSpace.xl),
        Grouped(
          children: [
            perk(Icons.bolt_rounded, 'جاهز فوراً', 'بلا تسجيل وبلا كلمة سر.'),
            perk(
              Icons.pin_rounded,
              'الرمز أمامك',
              'نلتقط رمز التفعيل من الرسالة ونضع بجانبه زر نسخ.',
            ),
            perk(
              Icons.timer_outlined,
              'يُحذف وحده',
              'بعد ساعة يُحذف العنوان ورسائله.',
            ),
          ],
        ),
        const SizedBox(height: CardsSpace.md),
        const _Caution(),
        const SizedBox(height: CardsSpace.xl),
        BusyButton(
          busy: inbox.stage == TempMailStage.creating,
          onPressed: inbox.create,
          child: const Text('أنشئ عنواناً'),
        ),
        const SizedBox(height: CardsSpace.md),
        const _Credit(),
      ],
    );
  }
}

class _EnvelopeArtDisc extends StatelessWidget {
  const _EnvelopeArtDisc();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(CardsRadii.card),
      gradient: const LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: _mailDeep,
      ),
      boxShadow: CardsShadows.hero,
    ),
    child: const Center(child: SizedBox(width: 150, child: _EnvelopeArt())),
  );
}

/// What the box must never be used for.
class _Caution extends StatelessWidget {
  const _Caution();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(CardsSpace.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(CardsRadii.tile),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 20,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: CardsSpace.sm),
          Expanded(
            child: Text(
              'لا تستخدمه لحساب مهمّ أو لحساب فيه مال: بعد حذفه لا يمكن '
              'استعادة كلمة السر عبره.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The visible link back mail.tm's terms ask for.
class _Credit extends StatelessWidget {
  const _Credit();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(
        text: 'الخدمة مقدّمة من ',
        children: [
          TextSpan(
            text: 'mail.tm',
            style: TextStyle(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// A live address and its messages.
class _Box extends StatelessWidget {
  const _Box({required this.inbox});

  final TempInbox inbox;

  @override
  Widget build(BuildContext context) {
    return _Column(
      children: [
        _AddressCard(inbox: inbox),
        const SizedBox(height: CardsSpace.xl),
        if (inbox.messages.isEmpty)
          const _Waiting()
        else
          Grouped(
            title: 'الرسائل الواردة · ${inbox.messages.length}',
            children: [
              for (final (i, m) in inbox.messages.indexed)
                AppearRise(
                  key: ValueKey(m.at),
                  delay: Duration(milliseconds: 40 * i),
                  child: _MessageRow(
                    message: m,
                    onTap: () {
                      inbox.open(m);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TempMessagePage(message: m),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        const SizedBox(height: CardsSpace.lg),
        const _Credit(),
      ],
    );
  }
}

/// The address, big and copyable, and how long it lives.
class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.inbox});

  final TempInbox inbox;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final white = Colors.white.withValues(alpha: 0.82);
    return Container(
      padding: const EdgeInsets.all(CardsSpace.lg + CardsSpace.xs),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(CardsRadii.card),
        boxShadow: CardsShadows.hero,
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: _mailDeep,
          stops: [0, 0.55, 1],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'عنوانك المؤقت',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: _amber,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              _Countdown(inbox: inbox),
            ],
          ),
          const SizedBox(height: CardsSpace.sm),
          SizedBox(
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: _Ltr(
                inbox.address,
                style: PointyTypography.numeric(theme.textTheme.titleLarge!)
                    .copyWith(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: CardsSpace.xs),
          Text(
            'انسخه والصقه في الموقع، والرسائل تظهر هنا وحدها.',
            style: theme.textTheme.bodySmall?.copyWith(color: white),
          ),
          const SizedBox(height: CardsSpace.lg),
          Row(
            children: [
              Expanded(
                child: _CopyButton(
                  text: inbox.address,
                  label: 'نسخ العنوان',
                  onDeep: true,
                ),
              ),
              const SizedBox(width: CardsSpace.sm),
              OutlinedButton.icon(
                onPressed: inbox.create,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                  minimumSize: const Size(0, 44),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('عنوان جديد'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The minutes left, on a glass capsule.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.inbox});

  final TempInbox inbox;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _tick = Timer.periodic(
    const Duration(seconds: 30),
    (_) => setState(() {}),
  );

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          Text(
            _left(widget.inbox.left),
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// An empty box listening: a breathing dot, and two rows still to come.
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget ghost() => Padding(
      padding: const EdgeInsets.all(CardsSpace.lg),
      child: Row(
        children: [
          const Skeleton(width: 40, height: 40, radius: 20),
          const SizedBox(width: CardsSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Skeleton(width: 110, height: 12),
                SizedBox(height: CardsSpace.sm),
                Skeleton(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
    return Grouped(
      title: 'الرسائل الواردة',
      children: [
        Padding(
          padding: const EdgeInsets.all(CardsSpace.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: _Breathing(),
              ),
              const SizedBox(width: CardsSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'بانتظار أول رسالة…',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: CardsSpace.xs),
                    Text(
                      'اطلب الرمز من الموقع الآن، وسيظهر هنا خلال ثوانٍ. لا '
                      'حاجة لتحديث الصفحة.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ghost(),
        ghost(),
      ],
    );
  }
}

/// A dot that breathes while the box listens.
class _Breathing extends StatefulWidget {
  const _Breathing();

  @override
  State<_Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<_Breathing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context) && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 1.0).animate(_pulse),
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// A sender's initial in a coloured disc.
class _SenderMark extends StatelessWidget {
  const _SenderMark({required this.name, this.size = 40});

  final String name;
  final double size;

  static const _tints = [
    Color(0xFFE1306C),
    Color(0xFF5865F2),
    Color(0xFF00C4CC),
    Color(0xFFF59E0B),
  ];

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _tints[name.codeUnitAt(0) % _tints.length],
      shape: BoxShape.circle,
    ),
    child: Text(
      name.characters.first.toUpperCase(),
      style: TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w800,
        fontSize: size * 0.42,
      ),
    ),
  );
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({required this.message, required this.onTap});

  final TempMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = message.code;
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(CardsSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SenderMark(name: message.sender),
            const SizedBox(width: CardsSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          message.sender,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: message.read
                                ? FontWeight.w600
                                : FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        _ago(message.at),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                        ),
                      ),
                      if (!message.read) ...[
                        const SizedBox(width: CardsSpace.sm),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    message.subject,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  if (code != null) ...[
                    const SizedBox(height: CardsSpace.sm),
                    Pill(
                      text: 'الرمز \u2066$code\u2069',
                      tone: PillTone.success,
                      icon: Icons.pin_rounded,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- a message ---------------------------------------------------------------

/// One message: its code lifted out on top, ready to copy, then the text.
class TempMessagePage extends StatelessWidget {
  const TempMessagePage({super.key, required this.message});

  final TempMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = message.code;
    final link = message.link;
    final muted = theme.colorScheme.onSurfaceVariant;
    return SideBack(
      child: Scaffold(
        extendBodyBehindAppBar: GlassBar.extendsBody,
        appBar: GlassBar(title: Text(message.sender)),
        body: Builder(
          builder: (context) => _Column(
            children: [
              Row(
                children: [
                  _SenderMark(name: message.sender, size: 44),
                  const SizedBox(width: CardsSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(message.sender, style: theme.textTheme.titleSmall),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _Ltr(
                            message.from,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _ago(message.at),
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                ],
              ),
              const SizedBox(height: CardsSpace.lg),
              Text(
                message.subject,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (code != null) ...[
                const SizedBox(height: CardsSpace.lg),
                _CodeCard(code: code),
              ],
              const SizedBox(height: CardsSpace.lg),
              Grouped(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(CardsSpace.lg),
                    child: SelectableText(
                      message.body,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.7),
                    ),
                  ),
                  if (link != null)
                    ListTile(
                      leading: Icon(
                        Icons.open_in_new_rounded,
                        color: theme.colorScheme.primary,
                      ),
                      title: const Text('فتح رابط التفعيل'),
                      subtitle: _Ltr(Uri.parse(link).host),
                      onTap: Haptics.tap,
                    ),
                ],
              ),
              const SizedBox(height: CardsSpace.md),
              Text(
                'تُحذف الرسالة مع العنوان.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The code, in large digits, and the button that copies it.
class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spaced = code.length == 6
        ? '${code.substring(0, 3)} ${code.substring(3)}'
        : code;
    return Container(
      padding: const EdgeInsets.all(CardsSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(CardsRadii.card),
      ),
      child: Column(
        children: [
          Text(
            'رمز التفعيل',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: CardsSpace.xs),
          _Ltr(
            spaced,
            style: PointyTypography.numeric(theme.textTheme.displaySmall!)
                .copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 4,
                ),
          ),
          const SizedBox(height: CardsSpace.md),
          _CopyButton(text: code, label: 'نسخ الرمز', big: true),
        ],
      ),
    );
  }
}
