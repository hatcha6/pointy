import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../data/models/offer.dart';
import '../offers/offer_text.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../core/money.dart';
import '../../core/phone.dart';
import '../../data/models/catalog.dart';
import '../../data/models/order.dart';
import '../../design/cards_theme.dart';
import '../../design/cards_tokens.dart';
import '../../shared/card_art.dart';
import '../../shared/cards_scope.dart';
import '../../shared/grouped.dart';
import '../../shared/method_tile.dart';
import '../../shared/money_text.dart';
import '../../shared/relay_error_text.dart';
import '../orders/order_progress_page.dart';
import 'checkout_model.dart';
import 'payer_dialog.dart';
import 'payment_memory.dart';
import '../../shared/haptics.dart';
import '../../shared/shake.dart';
import '../../core/analytics/analytics.dart';
import '../../shared/name_text.dart';
import '../../data/models/account_target.dart';
import '../topup/account_form_model.dart';
import '../topup/topup_text.dart';
import '../../shared/motion.dart';
import '../../shared/micro.dart';

/// Checkout in one sheet, laid out like a wallet's pay sheet: what is bought,
/// how it is paid (one row, «تغيير» to pick another), what it costs line by
/// line, and one button. Then the order's own page.
Future<void> showCheckout(
  BuildContext context, {
  required CardBrand brand,
  required CardItem item,
  int quantity = 1,
  AccountFormModel? account,
  VoidCallback? onEditAccount,
  Map<String, String> orderAccount = const {},
  List<String> bundleItems = const [],
}) async {
  final dependencies = CardsScope.of(context);
  final model = CheckoutModel(
    orders: dependencies.orders,
    brand: brand,
    item: item,
    quantity: quantity,
    payments: dependencies.payments,
    account: account,
    orderAccount: orderAccount,
    bundleItems: bundleItems,
  )..load();
  final order = await showModalBottomSheet<CardOrder>(
    context: context,
    routeSettings: screenSettings('checkout'),
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CheckoutSheet(model: model, onEditAccount: onEditAccount),
  );
  var placed = order;
  if (placed == null) {
    // Closed (swiped away, the back gesture) while «ادفع» was still being
    // answered: the order may be placed, even paid from the credit, and it
    // goes on to its page as if the sheet had stayed.
    final late = await model.placing;
    final waitsForCode =
        late != null &&
        late.status == OrderStatus.awaitingPayment &&
        late.nextAction == 'otp';
    if (late != null && !waitsForCode) {
      placed = late;
    }
  }
  model.dispose();
  if (placed == null || !context.mounted) {
    return;
  }
  await OrderProgressPage.open(
    context,
    order: placed,
    brand: brand,
    fresh: true,
  );
}

class CheckoutSheet extends StatefulWidget {
  const CheckoutSheet({super.key, required this.model, this.onEditAccount});

  final CheckoutModel model;

  /// Back to the brand's page to change the account a top-up goes to.
  final VoidCallback? onEditAccount;

  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  final _otp = TextEditingController();
  final _otpShake = ShakeController();

  CheckoutModel get model => widget.model;

  /// The checkout and the account it sends to: either changing redraws it.
  late final Listenable _changes = Listenable.merge([model, ?model.account]);

  @override
  void initState() {
    super.initState();
    // Signed in by now: the game can be asked whose account it is. A look-up
    // the brand page already has is not asked again.
    model.account?.lookUp();
  }

  /// Whether the account lets the payment go ahead: looked up (or there is
  /// no look-up), and not refused by the game.
  bool get _accountReady {
    final account = model.account;
    return account == null || (account.checkSettled && !account.refused);
  }

  void _editAccount() {
    Navigator.of(context).pop();
    widget.onEditAccount?.call();
  }

  @override
  void dispose() {
    _otp.dispose();
    _otpShake.dispose();
    super.dispose();
  }

  Future<void> _pickMethod() async {
    final options = model.options;
    if (options == null) {
      return;
    }
    final chosen = await showModalBottomSheet<PaymentMethod>(
      context: context,
      routeSettings: screenSettings('payment_method'),
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => _MethodPicker(
        methods: options.methods,
        selected: model.method,
        saved: {
          for (final payer in CardsScope.of(context).payments.saved)
            payer.method: payer.masked,
        },
      ),
    );
    if (chosen != null) {
      model.choose(chosen);
    }
  }

  Future<void> _pay() async {
    if (model.busy) {
      return;
    }
    // Asked only for a wallet with no number kept: one the payer paid from
    // before pays at once (its own code still confirms it).
    PayerDetails? details;
    if (model.mustAskPayer) {
      details = await _askPayer();
      if (details == null || !mounted) {
        return;
      }
    }
    Haptics.tap();
    final order = await model.pay(payer: details);
    if (!mounted) {
      return;
    }
    if (order == null) {
      final error = model.error;
      if (error != null) {
        relayErrorIsPassing(error) ? Haptics.warning() : Haptics.error();
      }
      return;
    }
    // A wallet payment waits for its code here; anything else goes on to
    // the order's page.
    if (order.status == OrderStatus.awaitingPayment &&
        order.nextAction == 'otp') {
      return;
    }
    _handOver(order);
  }

  /// The wallet's number, typed: from the one kept (to change it), else the
  /// account's own phone.
  Future<PayerDetails?> _askPayer({PayerDetails? from}) {
    final session = CardsScope.of(context).auth.session.value;
    return showPayerDialog(
      context,
      method: model.method!,
      amount: model.toPay,
      initial: from,
      phone: session == null
          ? ''
          : LibyanPhone.display(session.phone.replaceFirst('218', '')),
    );
  }

  Future<void> _changePayer() async {
    final details = await _askPayer(from: model.payer);
    if (details != null && mounted) {
      Haptics.select();
      model.choosePayer(details);
    }
  }

  /// The order page takes every order the sheet is done with, however it
  /// ended: a card on its way, money back in credit, a payment that did not
  /// go through. The feel says which before the page does.
  void _handOver(CardOrder order) {
    switch (order.status) {
      // Still to be paid, on the bank's page: nothing has happened yet.
      case OrderStatus.awaitingPayment:
        break;
      case OrderStatus.paid || OrderStatus.fulfilling || OrderStatus.delivered:
        Haptics.success();
      default:
        Haptics.warning();
    }
    Navigator.of(context).pop(order);
  }

  Future<void> _confirm() async {
    if (_otp.text.length < 4) {
      return;
    }
    final order = await model.confirm(_otp.text);
    if (!mounted || order == null) {
      return;
    }
    if (order.status != OrderStatus.awaitingPayment) {
      _handOver(order);
    } else if (model.error != null) {
      Haptics.error();
      _otpShake.shake();
      _otp.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final order = model.order;
        final waitingForCode =
            order != null &&
            order.status == OrderStatus.awaitingPayment &&
            order.nextAction == 'otp';
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              CardsSpace.gutter,
              0,
              CardsSpace.gutter,
              CardsSpace.xl,
            ),
            child: AnimatedSize(
              duration: CardsMotion.standard,
              curve: CardsMotion.curve,
              child: CardsSwitcher(
                kind: SwitchKind.steps,
                back: !waitingForCode,
                alignment: Alignment.topCenter,
                child: waitingForCode
                    ? _walletCodeStep(context, order)
                    : _reviewStep(context),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _reviewStep(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final item = model.item;
    final label = item.label.isNotEmpty
        ? item.label
        : '${item.faceValue} ${item.faceCurrency}';
    final method = model.method;
    return Column(
      key: const ValueKey('review'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.checkoutTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: CardsSpace.lg),
        Row(
          children: [
            SizedBox(width: 96, child: CardArt(brand: model.brand, radius: 10)),
            const SizedBox(width: CardsSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameText(
                    model.brand.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    model.account == null && !model.isBundle
                        ? '$label × ${model.quantity}'
                        : label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: CardsSpace.xl),
        Grouped(
          children: [
            if (model.account case final account?)
              _AccountRow(account: account, onEdit: _editAccount),
            if (!model.creditCovers)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: CardsSpace.lg,
                ),
                onTap: model.options == null ? null : _pickMethod,
                leading: method != null
                    ? MethodMark(method: method)
                    : SizedBox(
                        width: 48,
                        height: 32,
                        child: Center(
                          // Turning only while there is something to wait
                          // for: not over ways to pay that failed to load.
                          child: model.loading
                              ? const CircularProgressIndicator(strokeWidth: 2)
                              : Icon(
                                  Icons.credit_card_off_rounded,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                        ),
                      ),
                title: Text(
                  l10n.paymentMethodLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                subtitle: Text(
                  method == null ? '—' : methodName(context, method),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                // Nothing to change to until the ways to pay are read.
                trailing: model.options == null
                    ? null
                    : Text(
                        l10n.changeAction,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: CardsTheme.link(theme),
                        ),
                      ),
              ),
            if (model.needsPayerDetails)
              if (model.payer case final payer?)
                PayerRow(payer: payer, method: method!, onChange: _changePayer),
            if (model.availableOffer case final offer?)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: CardsSpace.lg,
                ),
                secondary: Icon(
                  offer.forEveryone
                      ? Icons.local_offer_rounded
                      : Icons.card_giftcard_rounded,
                  color: const Color(0xFFD92D20),
                ),
                value: model.useOffer,
                onChanged: (value) {
                  Haptics.select();
                  model.setUseOffer(value);
                },
                title: Text(offer.title, style: theme.textTheme.titleSmall),
                subtitle: Text(
                  l10n.offerSaves(
                    formatMoney(l10n, offer.discountOn(model.line)),
                  ),
                ),
              ),
            if (_nudge(context) case (final offer, final nudge))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: CardsSpace.lg,
                ),
                leading: Icon(
                  Icons.trending_up_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                title: Text(nudge.text, style: theme.textTheme.titleSmall),
                subtitle: model.availableOffer == offer
                    ? null
                    : Text(offer.title),
              ),
            if (model.credit.isPositive)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: CardsSpace.lg,
                ),
                secondary: const Icon(Icons.account_balance_wallet_rounded),
                value: model.useCredit,
                onChanged: (value) {
                  Haptics.select();
                  model.setUseCredit(value);
                },
                title: Text(
                  l10n.useCredit(formatMoney(l10n, model.credit)),
                  style: theme.textTheme.titleSmall,
                ),
              ),
          ],
        ),
        const SizedBox(height: CardsSpace.lg),
        _Totals(model: model),
        // The error opens its own space and fades in, rather than shoving
        // the button down in one frame.
        AnimatedSize(
          duration: CardsMotion.standard,
          curve: CardsMotion.curve,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: CardsMotion.fast,
            child: switch ((model.error, model.priceMovedTo)) {
              (final error?, _) => Padding(
                key: ValueKey(relayErrorText(l10n, error)),
                padding: const EdgeInsets.only(top: CardsSpace.md),
                child: _ErrorLine(
                  text: relayErrorText(l10n, error),
                  passing: relayErrorIsPassing(error),
                ),
              ),
              // A fresh quote moved the price while the sheet was open: the
              // totals already show it, and this says so before the tap.
              (null, final moved?) => Padding(
                key: ValueKey('moved-${moved.dirhams}'),
                padding: const EdgeInsets.only(top: CardsSpace.md),
                child: _ErrorLine(
                  text: l10n.errPriceChanged(formatMoney(l10n, moved)),
                  passing: true,
                ),
              ),
              _ => const SizedBox(width: double.infinity),
            },
          ),
        ),
        const SizedBox(height: CardsSpace.xl),
        if (model.loadFailed)
          // The ways to pay could not be read (a connection that dropped):
          // read them again from here, rather than closing the sheet.
          FilledButton(
            onPressed: () {
              Haptics.tap();
              model.load();
            },
            child: Text(l10n.retryAction),
          )
        else
          BusyButton(
            busy: model.busy,
            onPressed:
                model.unavailable ||
                    !_accountReady ||
                    (!model.creditCovers && model.method == null)
                ? null
                : _pay,
            child: Text(
              model.unavailable
                  ? l10n.itemUnavailableAction
                  : model.creditCovers
                  ? l10n.payFromCredit
                  : l10n.payAmount(formatMoney(l10n, model.toPay)),
            ),
          ),
        const SizedBox(height: CardsSpace.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.lock_rounded,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: CardsSpace.xs),
            Flexible(
              child: Text(
                l10n.securePaymentNote,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _walletCodeStep(BuildContext context, CardOrder order) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // The order's own method, whatever is selected on the review step.
    final method =
        model.options?.methods
            .where((m) => m.key == order.method)
            .firstOrNull ??
        model.method;
    final name = method == null ? '' : methodName(context, method);
    return Column(
      key: const ValueKey('wallet-code'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (method != null) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: MethodMark(method: method, width: 64, height: 42),
          ),
          const SizedBox(height: CardsSpace.lg),
        ],
        Text(l10n.walletCodeTitle(name), style: theme.textTheme.headlineSmall),
        const SizedBox(height: CardsSpace.xs),
        Text(
          l10n.walletCodeBody(name, formatMoney(l10n, order.amountToPay)),
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: CardsSpace.xl),
        Shake(
          controller: _otpShake,
          child: TextField(
            controller: _otp,
            autofocus: true,
            enabled: !model.busy,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(8),
            ],
            style: PointyTypography.numeric(theme.textTheme.headlineMedium!)
                .copyWith(letterSpacing: 10, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              hintText: '••••••',
              errorText: model.error == null
                  ? null
                  : relayErrorText(l10n, model.error!),
              errorMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _confirm(),
          ),
        ),
        const SizedBox(height: CardsSpace.xl),
        BusyButton(
          busy: model.busy,
          onPressed: _otp.text.length < 4 ? null : _confirm,
          child: Text(l10n.confirmPayment),
        ),
        const SizedBox(height: CardsSpace.sm),
        TextButton(
          onPressed: model.busy
              ? null
              : () async {
                  await model.cancel();
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
          child: Text(l10n.cancelOrder),
        ),
      ],
    );
  }
}

/// «إلى»: the account a top-up goes to, as the relay will read it, with
/// what the game said of it (the player's name, or that there is no such
/// account), or a word to check it when it cannot be looked up.
extension on _CheckoutSheetState {
  /// A nudge to a better deal on this order: one more card for a bundle, a
  /// little more for the next tier, an offer's minimum. Told once to
  /// analytics.
  (CardOffer, ({String text, String kind}))? _nudge(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final model = widget.model;
    for (final offer in model.coveringOffers) {
      if (offerNudge(l10n, offer, model.line) case final nudge?) {
        model.nudgeShown(offer, nudge.kind);
        return (offer, nudge);
      }
    }
    return null;
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.onEdit});

  final AccountFormModel account;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final target = account.target;
    final kind = kindKey(target.kind);
    final status = account.check?.status;
    final checking = account.checkState == CheckState.checking;
    final (Color color, String text) = switch (account.checkState) {
      CheckState.checking => (scheme.onSurfaceVariant, l10n.accountChecking),
      CheckState.done when status == AccountStatus.valid => (
        scheme.tertiary,
        account.playerName.isNotEmpty
            ? l10n.accountPlayer(isolatedName(account.playerName))
            : l10n.accountFound(kind),
      ),
      CheckState.done when status == AccountStatus.invalid => (
        scheme.error,
        l10n.accountNotFound(kind),
      ),
      CheckState.done when status == AccountStatus.unconfirmed => (
        scheme.onSurfaceVariant,
        l10n.accountUnconfirmed,
      ),
      CheckState.failed => (scheme.onSurfaceVariant, l10n.accountUnconfirmed),
      _ => (scheme.onSurfaceVariant, l10n.accountUnchecked(kind)),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CardsSpace.lg,
        CardsSpace.md,
        CardsSpace.sm,
        CardsSpace.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              kindIcon(target.kind),
              size: 20,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: CardsSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.sendToLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  accountShown(target.line(account.values)),
                  textDirection: TextDirection.ltr,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PointyTypography.numeric(theme.textTheme.titleMedium!)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                AnimatedSwitcher(
                  duration: CardsMotion.fast,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: AlignmentDirectional.topStart,
                    children: [...previous, ?current],
                  ),
                  child: Row(
                    key: ValueKey(text),
                    children: [
                      if (checking) ...[
                        const SizedBox.square(
                          dimension: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.6),
                        ),
                        const SizedBox(width: 6),
                      ] else if (status == AccountStatus.valid) ...[
                        Icon(Icons.verified_rounded, size: 15, color: color),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          text,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: color,
                            fontWeight: status == AccountStatus.valid
                                ? FontWeight.w700
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onEdit, child: Text(l10n.editAction)),
        ],
      ),
    );
  }
}

class _MethodPicker extends StatelessWidget {
  const _MethodPicker({
    required this.methods,
    required this.selected,
    this.saved = const {},
  });

  final List<PaymentMethod> methods;
  final PaymentMethod? selected;

  /// Each wallet's number kept, by its method, as it may be shown.
  final Map<String, String> saved;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          CardsSpace.gutter,
          0,
          CardsSpace.gutter,
          CardsSpace.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.choosePaymentMethod,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: CardsSpace.lg),
            Grouped(
              children: [
                for (final method in methods)
                  MethodRow(
                    method: method,
                    detail: saved[method.key],
                    selected: method.key == selected?.key,
                    onTap: () {
                      Haptics.select();
                      Navigator.of(context).pop(method);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.model});

  final CheckoutModel model;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget line(String label, Money amount, {bool negative = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: CardsSpace.sm),
          Text(
            '${negative ? '− ' : ''}${formatMoney(l10n, amount)}',
            style: PointyTypography.numeric(theme.textTheme.bodyMedium!),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: CardsSpace.xs),
      child: Column(
        children: [
          line(l10n.lineSubtotal, model.subtotal),
          if (model.discount.isPositive)
            line(l10n.lineDiscount, model.discount, negative: true),
          if (model.creditApplied.isPositive)
            line(l10n.lineCredit, model.creditApplied, negative: true),
          if (model.fee.isPositive) line(l10n.lineFee, model.fee),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: CardsSpace.sm),
            child: Divider(),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.lineTotal,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: CardsSpace.sm),
              ValueSwitcher(
                value: model.toPay,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  formatMoney(l10n, model.toPay),
                  style: PointyTypography.numeric(
                    theme.textTheme.headlineSmall!,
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

/// Why the payment did not start. A passing problem (no connection, the
/// gateway busy) is a soft amber with a clock: try again in a moment. A
/// refusal (declined, wrong details) is red: something needs changing.
class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text, required this.passing});

  final String text;
  final bool passing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground, icon) = passing
        ? (
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
            Icons.schedule_rounded,
          )
        : (
            scheme.error.withValues(alpha: 0.08),
            scheme.error,
            Icons.error_outline_rounded,
          );
    return Container(
      padding: const EdgeInsets.all(CardsSpace.md),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(CardsRadii.field),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground, size: 20),
          const SizedBox(width: CardsSpace.sm),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
