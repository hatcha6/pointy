// The virtual Visa card concept's data, shaped as the relay would hand it to
// the app after reading ScarabPay (`Card`, `CardTransaction`, `Product` in
// https://business.scarabpay.com/developers/api#objects). Dev only, safe to
// delete; see VIRTUAL_CARDS_PLAN.md.

import 'dart:math' as math;

import '../../src/core/money.dart';

/// A card's state, as ScarabPay names it.
enum VcardStatus { pending, active, frozen, terminated, expired, failed }

/// An amount in US cents: the card's own currency. ScarabPay sends every
/// amount as integer minor units, never a float.
extension type const Usd(int cents) {
  /// "15.49" (no sign, no symbol).
  String get plain =>
      '${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}';

  /// "$15.49", isolated left to right so it sits in an Arabic sentence.
  String get text => '\u2066\$$plain\u2069';

  /// What the customer pays for it in dinars at [rate] (dirhams per dollar).
  Money inDinars(int rate) => Money((cents * rate / 100).ceil());
}

/// A virtual Visa card the customer holds.
class VirtualCard {
  const VirtualCard({
    required this.id,
    required this.nickname,
    required this.last4,
    required this.expiry,
    required this.status,
    required this.balance,
    this.declines = 0,
  });

  final String id;

  /// `name_on_card`: Latin letters, 2–50, the customer's own label.
  final String nickname;
  final String last4;

  /// MM/YY.
  final String expiry;
  final VcardStatus status;
  final Usd balance;

  /// `decline_violations.count`: the third terminates the card.
  final int declines;

  static const declineLimit = 3;

  bool get frozen => status == VcardStatus.frozen;
}

/// What ScarabPay reports against a card.
enum TxnType {
  authorization,
  capture,
  refund,
  reversal,
  decline,
  verification,
  funding,
  withdrawal,
}

enum TxnStatus { pending, completed, declined, reversed }

/// `channel`: where the card was used.
enum TxnChannel { online, pos, atm }

class CardTxn {
  const CardTxn({
    required this.id,
    required this.type,
    required this.status,
    required this.amount,
    required this.at,
    this.merchant,
    this.declineReason,
    this.channel,
  });

  final String id;
  final TxnType type;
  final TxnStatus status;

  /// Always positive: [type] carries the direction.
  final Usd amount;
  final DateTime at;
  final String? merchant;

  /// One of ScarabPay's fixed English sentences, translated by the app.
  final String? declineReason;
  final TxnChannel? channel;

  /// Money onto the card: a load or a merchant giving it back.
  bool get incoming =>
      type == TxnType.funding ||
      type == TxnType.refund ||
      type == TxnType.reversal;
}

/// The product's limits and ScarabPay's fees, plus the company's own margin.
class VcardProduct {
  const VcardProduct({
    required this.minInitialLoad,
    required this.minRecharge,
    required this.issueFixed,
    required this.issueBps,
    required this.issueMin,
    required this.rechargeFixed,
    required this.rechargeBps,
    required this.rechargeMin,
    required this.margin,
  });

  final Usd minInitialLoad;
  final Usd minRecharge;
  final int issueFixed;
  final int issueBps;
  final int issueMin;
  final int rechargeFixed;
  final int rechargeBps;
  final int rechargeMin;

  /// The company's share on every load, in cents.
  final int margin;

  /// ScarabPay's formula: fixed + max(amount × bps / 10000, min), rounded up
  /// to the cent; the company's margin on top.
  Usd issueFee(Usd load) => Usd(_fee(load, issueFixed, issueBps, issueMin));
  Usd rechargeFee(Usd load) =>
      Usd(_fee(load, rechargeFixed, rechargeBps, rechargeMin));

  int _fee(Usd load, int fixed, int bps, int min) =>
      fixed + math.max<int>((load.cents * bps / 10000).ceil(), min) + margin;
}

/// The fixed English decline sentences ScarabPay sends, in the app's words.
String declineInArabic(String? reason) => switch (reason) {
  'Insufficient card balance.' => 'رصيد البطاقة غير كافٍ',
  'The card is frozen.' => 'البطاقة مجمّدة',
  'Incorrect security code.' => 'رمز الأمان (CVV) غير صحيح',
  _ => 'رفض البنك العملية',
};
