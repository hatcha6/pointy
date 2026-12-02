import 'dart:convert';

import 'order_report.dart';
import '../../core/code_text.dart';
import '../../core/money.dart';
import 'esim.dart';
import 'json.dart';

/// A customer's card order as the relay answers it.
class CardOrder {
  const CardOrder({
    required this.id,
    required this.status,
    required this.itemKey,
    required this.brandKey,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.total,
    this.discount = Money.zero,
    this.offerId = '',
    required this.creditUsed,
    required this.amountDue,
    required this.fee,
    required this.amountToPay,
    required this.method,
    required this.payerHint,
    required this.nextAction,
    required this.checkoutUrl,
    required this.errorCode,
    required this.codes,
    required this.codesPending,
    required this.createdAt,
    this.paidAt,
    this.completedAt,
    this.wait,
    this.report,
    this.account = '',
    this.accountValues = const {},
    this.toAccount = false,
    this.bundleItems = const [],
    this.bundleRefunded = const [],
    this.refunded = Money.zero,
    this.signature = 0,
  });

  factory CardOrder.fromJson(Map<String, dynamic> json) => CardOrder(
    signature: jsonEncode(json).hashCode,
    id: readString(json, 'id'),
    status: OrderStatus.parse(readString(json, 'status')),
    itemKey: readString(json, 'item'),
    brandKey: readString(json, 'brand'),
    name: readString(json, 'name'),
    quantity: readInt(json, 'quantity'),
    unitPrice: Money.parse(readString(json, 'unit_price')),
    total: Money.parse(readString(json, 'total')),
    discount: Money.parse(readString(json, 'discount')),
    offerId: readString(json, 'offer_id'),
    creditUsed: Money.parse(readString(json, 'credit_used')),
    amountDue: Money.parse(readString(json, 'amount_due')),
    fee: Money.parse(readString(json, 'fee')),
    amountToPay: Money.parse(readString(json, 'amount_to_pay')),
    method: readString(json, 'method'),
    payerHint: readString(json, 'payer_hint'),
    nextAction: readString(json, 'next_action'),
    checkoutUrl: readString(json, 'checkout_url'),
    errorCode: readString(json, 'error_code'),
    codes: [for (final c in readList(json, 'codes')) CardCode.fromJson(c)],
    codesPending: readBool(json, 'codes_pending'),
    createdAt: readTime(json, 'created_at'),
    paidAt: readTime(json, 'paid_at'),
    completedAt: readTime(json, 'completed_at'),
    wait: readInt(json, 'wait_seconds') > 0
        ? Duration(seconds: readInt(json, 'wait_seconds'))
        : null,
    report: switch (json['report']) {
      final Map<String, dynamic> report => OrderReport.fromJson(report),
      _ => null,
    },
    account: readString(json, 'account'),
    accountValues: {
      for (final MapEntry(:key, :value) in readMap(
        json,
        'account_values',
      ).entries)
        if (value is String) key: value,
    },
    toAccount: readString(json, 'delivery') == 'account',
    bundleItems: [
      for (final item in json['bundle_items'] as List? ?? const [])
        if (item is String) item,
    ],
    bundleRefunded: [
      for (final item in json['bundle_refunded'] as List? ?? const [])
        if (item is String) item,
    ],
    refunded: Money.parse(readString(json, 'refunded')),
  );

  /// A bundle's cards, as bought (item keys, one per part); empty for an
  /// order of one card.
  final List<String> bundleItems;

  /// A bundle's cards that could not be bought after the payment: their
  /// share went back to the customer's credit ([refunded]), and the rest
  /// were delivered.
  final List<String> bundleRefunded;

  /// What went back to the customer's credit for [bundleRefunded].
  final Money refunded;

  /// A bundle delivered without one of its cards, whose share is in credit.
  bool get partlyRefunded =>
      status == OrderStatus.delivered &&
      (errorCode == 'partly_refunded' || bundleRefunded.isNotEmpty);

  /// How many cards the order came to: a bundle's delivered cards, else
  /// its quantity.
  int get cardCount => bundleItems.isNotEmpty
      ? (bundleItems.length - bundleRefunded.length) * quantity
      : quantity;

  /// An eSIM or a top-up of one: no code to show, its own pages.
  bool get isEsim => EsimItems.isEsim(itemKey);

  /// An eSIM order's destination flag: its brand reads "esim:TR".
  String get esimCountry =>
      brandKey.startsWith('esim:') ? brandKey.substring(5) : '';

  final String id;
  final OrderStatus status;
  final String itemKey;
  final String brandKey;
  final String name;
  final int quantity;
  final Money unitPrice;
  final Money total;

  /// What an offer ([offerId]) took off [total], which is after it.
  final Money discount;
  final String offerId;
  final Money creditUsed;
  final Money amountDue;
  final Money fee;

  /// What the payer is charged through Dafa: amount due plus the fee.
  final Money amountToPay;
  final String method;
  final String payerHint;

  /// "otp" (type the wallet's code) or "hosted_page" (pay on Dafa's page).
  /// The relay's answer this order was read from, as a hash: two reads with
  /// the same one say exactly the same thing (0 for an order built by hand).
  final int signature;

  final String nextAction;
  final String checkoutUrl;
  final String errorCode;
  final List<CardCode> codes;
  final bool codesPending;
  final DateTime? createdAt;

  /// When the payment was proven: the card's wait starts here.
  final DateTime? paidAt;

  /// When it was delivered (or ended without a card).
  final DateTime? completedAt;

  /// How long the waiting page asks the customer to stay, from the relay,
  /// which pushes an ending only past it. Null from an older relay.
  final Duration? wait;

  /// The customer's latest report about this order, with our reply once we
  /// looked at it; null when they never reported it.
  final OrderReport? report;

  /// Whose account a top-up went to, on one line, as the customer typed it.
  final String account;

  /// The same account by field ("player_id": "5123…"), so it can be shown
  /// in the brand's own order with its labels; empty from an older relay.
  final Map<String, String> accountValues;

  /// Credit sent to an account: delivered with no code at all.
  final bool toAccount;

  /// Topped up: delivered to the account, nothing left to reveal.
  bool get toppedUp => toAccount && status == OrderStatus.delivered;
}

enum OrderStatus {
  awaitingPayment,
  paid,
  fulfilling,
  delivered,
  refunded,
  cancelled,
  failed,
  expired;

  static OrderStatus parse(String raw) => switch (raw) {
    'awaiting_payment' => awaitingPayment,
    'paid' => paid,
    'fulfilling' => fulfilling,
    'delivered' => delivered,
    'refunded' => refunded,
    'cancelled' => cancelled,
    'expired' => expired,
    _ => failed,
  };

  /// Still moving on its own: worth asking about again.
  bool get isOpen =>
      this == awaitingPayment || this == paid || this == fulfilling;
}

/// One card: the PIN to redeem, its serial, and how long it is good for.
class CardCode {
  const CardCode({
    required this.code,
    required this.serial,
    required this.expiry,
    this.brandKey = '',
    this.itemKey = '',
  });

  factory CardCode.fromJson(Map<String, dynamic> json) {
    final (:code, :pin) = splitLabelledCode(readString(json, 'code'));
    final serial = readString(json, 'serial');
    return CardCode(
      code: code,
      serial: serial.isEmpty ? pin : serial,
      expiry: readString(json, 'expiry'),
      brandKey: readString(json, 'brand'),
      itemKey: readString(json, 'item'),
    );
  }

  final String code;
  final String serial;
  final String expiry;

  /// The card this code is, in an order of several kinds (a bundle); empty
  /// where it is the order's own.
  final String brandKey;
  final String itemKey;
}

/// A way to pay through Dafa (`GET /v1/customers/payment-methods`).
class PaymentMethod {
  const PaymentMethod({
    required this.key,
    required this.provider,
    required this.name,
    required this.kind,
    required this.payer,
    required this.birthYear,
  });

  factory PaymentMethod.fromJson(Map<String, dynamic> json) => PaymentMethod(
    key: readString(json, 'key'),
    provider: readString(json, 'provider'),
    name: readString(json, 'name'),
    kind: readString(json, 'kind'),
    payer: readString(json, 'payer'),
    birthYear: readBool(json, 'birth_year'),
  );

  final String key;
  final String provider;
  final String name;

  /// "otp" or "hosted_page".
  final String kind;

  /// What identifies the payer: "phone", "card" or "" (bank cards).
  final String payer;
  final bool birthYear;
}

/// The checkout's options and the fee shown before paying.
class CheckoutOptions {
  const CheckoutOptions({
    required this.methods,
    required this.feePercent,
    required this.maxQuantity,
    required this.testMode,
  });

  factory CheckoutOptions.fromJson(Map<String, dynamic> json) =>
      CheckoutOptions(
        methods: [
          for (final m in readList(json, 'methods')) PaymentMethod.fromJson(m),
        ],
        feePercent: double.tryParse(readString(json, 'fee_percent')) ?? 0,
        maxQuantity: readInt(json, 'max_quantity'),
        testMode: readBool(json, 'test_mode'),
      );

  final List<PaymentMethod> methods;
  final double feePercent;
  final int maxQuantity;
  final bool testMode;

  /// The fee on [due], worked out the relay's way: the payment is grossed up
  /// so the gateway's share of the whole is covered, rounded up to the cent.
  /// The relay's own figure on the placed order is the one charged.
  Money feeOn(Money due) {
    if (feePercent <= 0 || feePercent >= 100 || !due.isPositive) {
      return Money.zero;
    }
    final keptBasis = ((100 - feePercent) * 1000).round();
    // charge in cents, rounded up: due(dirhams) * 100000 / kept / 10
    final numerator = due.dirhams * 100000;
    final denominator = keptBasis * 10;
    final cents = (numerator + denominator - 1) ~/ denominator;
    return Money(cents * 10) - due;
  }
}

/// The customer's in-app credit.
class CreditStatement {
  const CreditStatement({required this.balance, required this.entries});

  factory CreditStatement.fromJson(Map<String, dynamic> json) =>
      CreditStatement(
        balance: Money.parse(readString(json, 'balance')),
        entries: [
          for (final e in readList(json, 'entries')) CreditEntry.fromJson(e),
        ],
      );

  final Money balance;
  final List<CreditEntry> entries;
}

class CreditEntry {
  const CreditEntry({
    required this.kind,
    required this.amount,
    required this.orderId,
    required this.createdAt,
  });

  factory CreditEntry.fromJson(Map<String, dynamic> json) => CreditEntry(
    kind: readString(json, 'kind'),
    amount: Money.parse(readString(json, 'amount')),
    orderId: readString(json, 'order_id'),
    createdAt: readTime(json, 'created_at'),
  );

  final String kind;
  final Money amount;
  final String orderId;
  final DateTime? createdAt;
}
