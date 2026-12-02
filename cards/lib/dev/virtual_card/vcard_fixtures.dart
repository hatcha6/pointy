// Fake cards and activity for the virtual Visa card concept, shaped like
// ScarabPay's own examples. Dev only, safe to delete.

import 'vcard_models.dart';

/// Today's dollar, dirhams per dollar (fulus.ly, as the relay prices
/// FazerCards and Reloadly).
const int vcardRate = 7950;

const vcardProduct = VcardProduct(
  minInitialLoad: Usd(500),
  minRecharge: Usd(200),
  issueFixed: 250,
  issueBps: 200,
  issueMin: 125,
  rechargeFixed: 150,
  rechargeBps: 200,
  rechargeMin: 150,
  margin: 100,
);

const vcardSubscriptions = VirtualCard(
  id: '01KA7Y5T8B2VQD6MJ4H9CFNX3P',
  nickname: 'Subscriptions',
  last4: '4821',
  expiry: '09/29',
  status: VcardStatus.active,
  balance: Usd(4218),
  declines: 1,
);

const vcardShopping = VirtualCard(
  id: '01KA7Y9Q2M5RXHB8WD3F6NTC1K',
  nickname: 'Shopping',
  last4: '7730',
  expiry: '02/30',
  status: VcardStatus.frozen,
  balance: Usd(500),
);

const vcardCards = [vcardSubscriptions, vcardShopping];

DateTime _ago({int days = 0, int hour = 12, int minute = 0}) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days, hour, minute);
}

/// Newest first, as ScarabPay lists them.
List<CardTxn> vcardActivity() => [
  CardTxn(
    id: '01KA7Z9A',
    type: TxnType.authorization,
    status: TxnStatus.pending,
    amount: const Usd(599),
    merchant: 'SPOTIFY',
    channel: TxnChannel.online,
    at: _ago(hour: 14, minute: 12),
  ),
  CardTxn(
    id: '01KA7Z2M',
    type: TxnType.capture,
    status: TxnStatus.completed,
    amount: const Usd(1549),
    merchant: 'NETFLIX.COM',
    channel: TxnChannel.online,
    at: _ago(hour: 9, minute: 42),
  ),
  CardTxn(
    id: '01KA7Y8F',
    type: TxnType.decline,
    status: TxnStatus.declined,
    amount: const Usd(6420),
    merchant: 'AMAZON.COM',
    channel: TxnChannel.online,
    declineReason: 'Insufficient card balance.',
    at: _ago(days: 1, hour: 21, minute: 5),
  ),
  CardTxn(
    id: '01KA7Y7C',
    type: TxnType.funding,
    status: TxnStatus.completed,
    amount: const Usd(5000),
    at: _ago(days: 1, hour: 20, minute: 58),
  ),
  CardTxn(
    id: '01KA7X4D',
    type: TxnType.capture,
    status: TxnStatus.completed,
    amount: const Usd(1999),
    merchant: 'STEAMGAMES.COM',
    channel: TxnChannel.online,
    at: _ago(days: 3, hour: 23, minute: 30),
  ),
  CardTxn(
    id: '01KA7X2B',
    type: TxnType.refund,
    status: TxnStatus.completed,
    amount: const Usd(740),
    merchant: 'ALIEXPRESS',
    channel: TxnChannel.online,
    at: _ago(days: 3, hour: 11, minute: 4),
  ),
  CardTxn(
    id: '01KA7X1A',
    type: TxnType.verification,
    status: TxnStatus.completed,
    amount: const Usd(0),
    merchant: 'GOOGLE *PLAY',
    channel: TxnChannel.online,
    at: _ago(days: 5, hour: 16, minute: 20),
  ),
  CardTxn(
    id: '01KA7X0Z',
    type: TxnType.funding,
    status: TxnStatus.completed,
    amount: const Usd(2500),
    at: _ago(days: 5, hour: 16, minute: 2),
  ),
];

/// The 3-D Secure code ScarabPay's `card.activation_code` carries.
const vcardCode = (
  code: '483920',
  merchant: 'NETFLIX.COM',
  amount: Usd(1549),
  last4: '4821',
);

/// A card's own activity: the frozen one was loaded once and refused once.
List<CardTxn> vcardActivityOf(VirtualCard card) => card.frozen
    ? [
        CardTxn(
          id: '01KA7Y9R',
          type: TxnType.decline,
          status: TxnStatus.declined,
          amount: const Usd(1250),
          merchant: 'SHEIN.COM',
          channel: TxnChannel.online,
          declineReason: 'The card is frozen.',
          at: _ago(days: 2, hour: 18, minute: 40),
        ),
        CardTxn(
          id: '01KA7Y9Q',
          type: TxnType.funding,
          status: TxnStatus.completed,
          amount: const Usd(500),
          at: _ago(days: 6, hour: 10, minute: 15),
        ),
      ]
    : vcardActivity();
