// The virtual Visa card concept's screens by name, for the preview harness
// (`?screen=vcard…`, and `vcard-board` for all of them in phone frames).
// Dev only, safe to delete.

import 'package:flutter/material.dart';

import '../../src/core/push/push.dart';
import '../../src/shared/cards_scope.dart';
import 'vcard_activity.dart';
import 'vcard_fixtures.dart';
import 'vcard_load_sheet.dart';
import 'vcard_models.dart';
import 'vcard_secret_sheets.dart';
import 'vcard_wallet_page.dart';

/// The frames of `?screen=vcard-board`: (label, screen, dark). `vcard-push`
/// is left off: its notice drops in at the app's top, not inside a frame.
const vcardBoardFrames = <(String, String, bool)>[
  ('بطاقات Visa', 'vcard', false),
  ('أول مرة', 'vcard-empty', false),
  ('بطاقة جديدة', 'vcard-issue', false),
  ('شحن', 'vcard-topup', false),
  ('البيانات', 'vcard-details', false),
  ('إشعار 3-D Secure', 'vcard-lock', false),
  ('رمز الشراء', 'vcard-code', false),
  ('عملية مرفوضة', 'vcard-txn', false),
  ('مجمّدة', 'vcard-frozen', false),
  ('المزيد', 'vcard-more', false),
  ('بطاقات Visa · داكن', 'vcard', true),
  ('رمز الشراء · داكن', 'vcard-code', true),
];

class VcardSurface extends StatelessWidget {
  const VcardSurface({super.key, required this.screen});

  final String screen;

  @override
  Widget build(BuildContext context) => switch (screen) {
    'vcard-empty' => const VcardWalletPage(cards: []),
    'vcard-frozen' => const VcardWalletPage(initialCard: 1),
    'vcard-lock' => const VcardLockScreen(),
    'vcard-push' => const _PushHost(),
    'vcard-issue' => _SheetOver(open: (c) => showVcardLoadSheet(c)),
    'vcard-topup' => _SheetOver(
      open: (c) => showVcardLoadSheet(c, card: vcardSubscriptions),
    ),
    'vcard-details' => _SheetOver(
      open: (c) => showVcardDetailsSheet(c, vcardSubscriptions),
    ),
    'vcard-code' => _SheetOver(open: showVcardCodeSheet),
    'vcard-txn' => _SheetOver(
      open: (c) => showVcardTxnSheet(
        c,
        vcardActivity().firstWhere((t) => t.status == TxnStatus.declined),
        vcardSubscriptions,
      ),
    ),
    'vcard-more' => _SheetOver(
      open: (c) => showVcardMoreSheet(c, vcardSubscriptions),
    ),
    _ => const VcardWalletPage(),
  };
}

/// The cards page with a sheet opened over it on load.
class _SheetOver extends StatefulWidget {
  const _SheetOver({required this.open});

  final Future<void> Function(BuildContext context) open;

  @override
  State<_SheetOver> createState() => _SheetOverState();
}

class _SheetOverState extends State<_SheetOver> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.open(context));
  }

  @override
  Widget build(BuildContext context) => const VcardWalletPage();
}

/// The cards page, and a moment later the code arrives as the app's own
/// in-app notice (the one a late card's message uses); a tap opens it.
class _PushHost extends StatefulWidget {
  const _PushHost();

  @override
  State<_PushHost> createState() => _PushHostState();
}

class _PushHostState extends State<_PushHost> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (!mounted) {
        return;
      }
      const code = vcardCode;
      CardsScope.of(context).push.arrived(
        PushNotice(
          title: 'رمز تأكيد الشراء: ${code.code}',
          body:
              '${code.merchant} · ${code.amount.text} · البطاقة •••• ${code.last4}',
          onOpen: () => showVcardCodeSheet(context),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const VcardWalletPage();
}
