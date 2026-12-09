import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pointy_brand/pointy_brand.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../core/money.dart';
import '../../data/models/order.dart';
import '../../design/cards_tokens.dart';
import '../../shared/phone_input_formatter.dart';
import '../../shared/method_tile.dart';
import '../../shared/money_text.dart';
import '../../shared/motion.dart';
import 'payment_memory.dart';

/// What the wallet asks of the payer, asked only after "pay" (the same rule
/// as the shop wallet: nothing inline under the method list), or when the
/// payer changes the number kept. Returns the payer's number (phone or
/// wallet card), for Sadad the birth year, and whether to keep them.
///
/// [initial] fills it in (the number kept, to change); else a phone wallet
/// starts from the account's own [phone].
Future<PayerDetails?> showPayerDialog(
  BuildContext context, {
  required PaymentMethod method,
  required Money amount,
  String phone = '',
  PayerDetails? initial,
}) {
  return showCardsDialog<PayerDetails>(
    context: context,
    builder: (_) => _PayerDialog(
      method: method,
      amount: amount,
      phone: phone,
      initial: initial,
    ),
  );
}

class _PayerDialog extends StatefulWidget {
  const _PayerDialog({
    required this.method,
    required this.amount,
    required this.phone,
    this.initial,
  });

  final PaymentMethod method;
  final Money amount;
  final String phone;
  final PayerDetails? initial;

  @override
  State<_PayerDialog> createState() => _PayerDialogState();
}

class _PayerDialogState extends State<_PayerDialog> {
  late final _payer = TextEditingController(
    text:
        widget.initial?.payer ??
        (widget.method.payer == 'phone' ? widget.phone : ''),
  );
  late final _year = TextEditingController(
    text: widget.initial?.birthYear ?? '',
  );
  late bool _remember = widget.initial?.remember ?? true;
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _payer.dispose();
    _year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final method = widget.method;
    final mark = PaymentMethodMarks.of(method.provider);
    final numeric = PointyTypography.numeric(theme.textTheme.titleMedium!);
    return AlertDialog(
      // With the keyboard up the dialog loses most of its height; without
      // scrolling the content is clipped and the actions paint over the
      // "remember" row (seen on Sadad, which adds the birth-year field).
      scrollable: true,
      title: Row(
        children: [
          if (mark != null) ...[
            SizedBox(height: 28, width: 44, child: Image(image: mark)),
            const SizedBox(width: CardsSpace.sm),
          ],
          Expanded(child: Text(l10n.payerTitle(methodName(context, method)))),
        ],
      ),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.payAmount(formatMoney(l10n, widget.amount)),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: CardsSpace.lg),
            if (method.payer.isNotEmpty)
              TextFormField(
                controller: _payer,
                autofocus: _payer.text.isEmpty,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  PhoneInputFormatter(
                    allowed: RegExp(r'[0-9 ]'),
                    maxLength: 24,
                  ),
                ],
                style: numeric,
                decoration: InputDecoration(
                  labelText: method.payer == 'phone'
                      ? l10n.payerPhone
                      : l10n.payerCard,
                ),
                validator: (value) =>
                    (value ?? '').replaceAll(' ', '').length < 6
                    ? l10n.errInvalidPayer
                    : null,
              ),
            if (method.birthYear) ...[
              const SizedBox(height: CardsSpace.md),
              TextFormField(
                controller: _year,
                autofocus: _payer.text.isNotEmpty,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                style: numeric,
                decoration: InputDecoration(
                  labelText: l10n.payerBirthYear,
                  hintText: '1990',
                ),
                validator: (value) {
                  final year = int.tryParse(value ?? '');
                  return year == null ||
                          year < 1900 ||
                          year > DateTime.now().year
                      ? l10n.errInvalidPayer
                      : null;
                },
              ),
            ],
            const SizedBox(height: CardsSpace.sm),
            // Kept once the payment goes through, beside the saved cards.
            CheckboxListTile(
              value: _remember,
              onChanged: (on) => setState(() => _remember = on ?? true),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              title: Text(l10n.payerRemember),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancelAction),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(120, CardsSizes.touch),
          ),
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.of(context).pop(
                PayerDetails(
                  payer: _payer.text.replaceAll(' ', ''),
                  birthYear: _year.text,
                  remember: _remember,
                ),
              );
            }
          },
          child: Text(l10n.continueAction),
        ),
      ],
    );
  }
}
