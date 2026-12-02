# Virtual Visa Cards (ScarabPay) — Study

Status: **study + design concept**. Nothing ships. The concept screens are dev-only,
in `cards/lib/dev/virtual_card/`, reached from the card app's preview harness.

Source: ScarabPay Merchant API v1, <https://business.scarabpay.com/developers/api>,
and its OpenAPI 3.1 file (`/developers/api/openapi.yaml`), read 2026-12-02.

## 1. What we would build

In «دفتر كروت», starting with the **web build** (`cards.dftr.ly`), customers can:

- issue a virtual Visa card and load it in dollars, paying in dinars at today's rate
  (credit, Sadad, Moamalat, the wallets: the existing checkout);
- see the card's number, expiry and CVV for a minute, then it hides;
- top up, freeze and unfreeze, and terminate the card;
- see every transaction (merchant, amount, channel, why it was declined), live;
- receive the **3-D Secure code** a shop asks for as a **push notification**, and in
  the app.

## 2. The most important finding: how 3-D Secure works here

ScarabPay's 3-D Secure is **not** "approve this payment" from a push notification.
It is a **one-time code (OTP)**:

1. The customer pays on a shop's site (Netflix, Amazon). The shop's 3-D Secure page
   asks for a code.
2. ScarabPay sends us the webhook `card.activation_code` with `card_id`, `last4`,
   `purpose` (`purchase` or `wallet`), `activation_code`, `amount_minor`, `currency`,
   `merchant_name` and `expires_at`.
3. **We** get the code to the cardholder, by push and in the app. They type it on
   the shop's page.

That shapes the whole feature:

- **We are the only way the code reaches the customer.** It is sent once and never
  retried. ScarabPay does not keep it. If no endpoint answers 2xx, it is emailed to
  **our account owner**, not to the customer. A down relay means failed purchases.
- **Act inside the request.** For this one event, ScarabPay's guidance is to show
  the code straight away, not after a queue. It allows 15 s in total. Verify the
  signature, look up the card's customer, send the push, then answer 200.
- **Never store or log the code.** That includes our request logs, alerts and the
  Daftar MCP connector. To show the code in-app on a device that has no push, we
  may keep it in memory only, keyed by customer, until `expires_at`. That is a
  decision to confirm with ScarabPay.
- **`purpose: wallet`** is the same flow for adding the card to Apple Pay or Google
  Pay. Customers must choose "Email" when the wallet asks how to receive the code.
- **"Not me" means freeze.** Every code we show carries a one-tap «لم أطلب هذا
  الدفع: جمّد البطاقة», which calls `POST /cards/{card}/freeze`.

### Push on the web build: the gap to close

`cards/README.md`: *"The web build has none"* (no notifications). `Push.available`
is false on the web. The 3-D Secure feature needs:

- **Firebase Cloud Messaging for the web.** This means a `firebase-messaging-sw.js`
  service worker in `cards/web/`, a VAPID key, a `getToken` call, and that token
  registered with the relay like the phones' tokens. The relay already sends to one
  device's token (`relay/internal/fcm`).
- **Permission asked at a meaningful moment**: right after the first card is
  issued, the same pattern as asking after the first revealed card.
- **iPhone Safari delivers web push only to a site added to the Home Screen**
  (iOS 16.4+). `manifest.json` exists; we need an «أضف إلى الشاشة الرئيسية» prompt.
- **A fallback chain, because a code that never arrives is a failed payment:**
  web/phone push → in-app live notice (the app open on another tab; short poll or
  SSE while a code is pending) → **SMS through Resala**, which the relay already
  runs. SMS costs money and leaves a copy on the phone, so it is a fallback only,
  and the customer can opt out.

Concept screens: `vcard-lock` (lock screen), `vcard-push` (the app's own
`InAppNotices`), `vcard-code` (the code sheet with its countdown and the freeze
button).

## 3. ScarabPay at a glance

| Area | What the API gives |
| --- | --- |
| Auth | No bearer token. Every request is HMAC-SHA256 signed: a 7-line canonical string (method, full path with `/api/v1`, sorted query, key id, timestamp ±300 s, single-use nonce kept for 600 s, sha256 of the body) → `X-Signature`. Secret used as text, not base64-decoded. |
| Scopes | `cards.read`, `cards.write`, `cards.reveal`, `customers.*`, `deposits.*`. Use separate keys: a reconciliation key holding `cards.read` only. Add an IP allowlist (the relay's egress). |
| Money | Integer minor units, **USD**. Wallet funded with **USDT deposits** (trc20/bep20/erc20). Withdrawals happen only in the portal, with operator approval. |
| Idempotency | `Idempotency-Key` is required on issue, recharge, terminate (and withdraw). Kept 24 h. Same key with a different body → 422. Use **our order id** as the key, and serialise the body once. |
| Async | **202** means "pending", not failure. Poll `GET /cards/{card}` or wait for the webhook. Treating 202 as an error double-issues. |
| Lists | Cursor pagination, newest first, 1–100 per page. |
| Limits | 600 req/min per key. `provider_busy` (429) gaps: about 120 s between top-ups (counted from issue), about 30 s between freeze and unfreeze, one withdrawal per 5 min. Card details are rate-limited per account. |
| Test mode | Test keys get a simulated issuer and a pre-funded wallet. `POST /cards/{card}/simulate` produces purchases, declines and refunds through the real webhook path. That is ideal for our e2e tests. |
| Webhooks | One HTTPS endpoint on port 443, no redirects. Signed with `X-ScarabPay-Signature: t=…, v1=hex(HMAC(secret, "t.rawbody"))`. Deduplicate on `X-ScarabPay-Delivery`. 6 attempts over about 35 h, after which **the endpoint is disabled**. |

### Endpoints we'd use

| Customer action | Call |
| --- | --- |
| Can we issue? Fees? | `GET /products`, `GET /wallet` (`cardholder_verification`, plan, `available_minor`) |
| Issue | `POST /cards` `{product_id?, customer_id? \| name_on_card, amount_minor}` → 201 / 202 |
| List / one card | `GET /cards?customer_id=&status=`, `GET /cards/{card}` |
| Show number | `GET /cards/{card}/details` (`cards.reveal`): `type: details` (pan, cvv) or `type: secure_view` (one-time URL, Platinum) |
| Top up | `POST /cards/{card}/recharge` `{amount_minor}` (min $2) |
| Back to credit | `POST /cards/{card}/withdraw` (min $1, $1 must stay on the card) |
| Freeze / unfreeze | `POST /cards/{card}/freeze`, `/unfreeze` |
| Terminate | `POST /cards/{card}/terminate` `{reason: lost\|stolen\|fraud\|no_longer_needed\|other}`. Allowed only 24 h after issue. |
| Activity | `GET /cards/{card}/transactions`, and the `card.transaction` webhook (includes `card_balance_minor`) |
| KYC (merchant mode) | `POST /customers`, `PATCH`, `POST /customers/{id}/kyc`, `customer.kyc.*` webhooks |
| Funding | `POST/GET /deposit-addresses`, `GET /deposits`, `deposit.credited` webhook |

## 4. Decisions and risks to settle **before** building

1. **Can Libyan customers hold these cards at all?** This is a commercial and
   compliance question for ScarabPay, and it comes first. Merchant-mode KYC lists
   Nigerian/Ghanaian ID types (`bvn`, `nin`, `ghana_card`, …) and a
   supported-country list that may not include `LBY`. **Platform verification**
   (`cardholder_verification: platform`) needs only `name_on_card` and does no KYC
   on our side. That is the realistic path, but ScarabPay must confirm in writing
   that it covers our customers (AML, sanctions screening, Visa programme rules).
2. **PCI scope.** `GET /details` is signed with our secret, so it must run on the
   relay, and the full PAN/CVV then **passes through the relay**. That puts the
   relay in PCI DSS scope. Options:
   (a) prefer a product that returns `secure_view_url` (Platinum), opened in an
   iframe/web view so the number never touches us; or
   (b) a dedicated pass-through endpoint with no body logging, `no-store`, the
   number never persisted, and every reveal audited.
   **Recommend (a)** if the product's pricing allows it.
3. **The decline rule can destroy a card.** A purchase declined for low balance, an
   abandoned authorisation, or an attempt on a frozen card all count. The 2nd and
   3rd each cost a fee **charged to our wallet**, and the **3rd terminates the
   card**. Product response: push on every decline, an amber «رفض 1 من 3» banner,
   «اشحن الآن», and a reminder that a frozen card's declines count too. Pass the
   fee on, or absorb it as policy.
4. **Cross-border fee.** `card.fee_charged` with `kind: cross_border` applies to
   purchases outside the US, charged to **our** wallet. For Libyan customers buying
   from non-US merchants this is common, so it must be priced in (margin, or
   charged to the card).
5. **Dollar funding and pricing.** ScarabPay's wallet is USD, funded with USDT. This
   is the same pattern as FazerCards and Reloadly (`FX_FUNDING_PLAN.md`,
   `dollar_rate`). Load price in dinars = (load + ScarabPay fee + our margin) ×
   pricing rate, rounded up, and fixed at payment like a dollar card. A wallet
   low-balance alert goes through the existing ntfy alerts.
6. **The 24 h terminate block and the 120 s top-up gap** need UX: "cancel" during
   the first day means freeze now, terminate automatically later. A second top-up
   within 2 minutes is queued.
7. **App Store.** Start web-only (`CARDS_CHANNEL=web`) and Android (`play`/`apk`).
   On iOS, a financial service must come from an appropriately licensed company
   (guideline 3.2.1). The server already decides per channel what the iOS build is
   shown, so the shelf hides the entry there until cleared.
8. **Card limits.** Three live cards per cardholder (merchant mode), and the plan's
   `card_limit` for the whole account. Plan fees are monthly. Unpaid fees pause all
   live issuing (`402 plan: [payment_required]`), so alert on it.

## 5. Architecture (fits what exists)

```
cards app (Flutter, web first)
   │  relay customer API (Bearer customer token, like orders)
   ▼
relay (Go)  ── internal/scarabpay ──►  ScarabPay API (HMAC signer, idempotency = order id)
   ▲                                   │
   │  POST /v1/webhooks/scarabpay  ◄───┘  (signature, dedup on delivery id)
   │
   ├─ orders pipeline: "vcard_issue" / "vcard_recharge" orders, paid by the
   │  existing methods; a failure is refunded to credit (as card orders are)
   ├─ store: virtual_cards (customer ↔ scarab card id, last4, status, mode),
   │  vcard_transactions (from card.transaction, for the feed + push text)
   ├─ push: internal/fcm to the customer's device tokens (web + phones);
   │  SMS fallback via Resala for activation codes
   └─ alerts/console/MCP: wallet balance, plan status, fees, decline counts
      (never PAN, CVV or codes)
```

- **`relay/internal/scarabpay`**, shaped like `fazer`/`reloadly`: a client with the
  canonical-string signer (tested against the docs' worked example, which must give
  `f2HPicoyBZ26PG1LT6B97MDk/JdbfmUVcUyqDf5vNGg=`), a webhook verifier (tested
  against `8537115a…`), a 202 → reconcile loop, and the provider kill switch.
- **Orders, not raw calls.** Issue and recharge are orders: the customer pays, then
  the relay calls ScarabPay with `Idempotency-Key = order id`. A 422 `issue_failed`
  refunds to credit. A 202 waits for `card.issued` / `card.recharged` /
  `card.recharge_failed`. A 500 is replayed with the same key before anything is
  assumed. This reuses the order watcher and outcome panel the app already has.
- **App side**: `data/models/virtual_card.dart`,
  `data/repositories/virtual_cards_repository.dart`, `features/virtual_card/…`.
  Strings go into `l10n/app_ar.arb`. The concept's words are not in it yet.
- **Webhook ordering**: answer 200 fast. Handle `card.activation_code` inline;
  everything else is enqueued, then the current state is read from the API.

## 6. Screens (concept)

Built from the app's own pieces: `Grouped`, `Pill`, `SectionHeader`, `Pressable`,
`TiltCard`, `GlassBar`/`SideBack`, `InAppNotices`, the credit card's teal and
rings, and the brand's numeric type. The bundle concept and this one now share
`lib/dev/concept_parts.dart` (summary line, frosted action bar).

`make cards-preview`, then `?screen=vcard-board` for all of them, or one at a time:

| `?screen=` | What it shows |
| --- | --- |
| `vcard` | The cards (swipe), balance in $ with ≈ dinars, شحن / البيانات / تجميد / المزيد, the decline banner, activity by day |
| `vcard-empty` | First visit: what the card is for, four promises, «أصدر بطاقتك» |
| `vcard-issue` | New card: live preview with its name, amount chips, fee, total in dinars at today's rate |
| `vcard-topup` | Top-up: balance after, fee, total in dinars |
| `vcard-details` | Number / expiry / CVV with copy, hidden after a 60 s countdown |
| `vcard-lock` | The 3-D Secure code as a lock-screen push |
| `vcard-push` | The same code arriving in the app (`InAppNotices`) |
| `vcard-code` | The code sheet: big code, countdown, copy, «لم أطلب هذا الدفع: جمّد البطاقة» |
| `vcard-txn` | A declined transaction: the reason in Arabic, the 1-of-3 warning, report |
| `vcard-frozen` | A frozen card: slate, snowflake, «تشغيل», declines-still-count note |
| `vcard-more` | Apple/Google Pay, notifications, rename, back to credit, statement, lost/stolen, terminate |

Add `&theme=dark` for dark mode.

## 7. More we can offer (beyond issue + transactions)

All of the following are possible with the API as documented.

- **A push per transaction**, «دفعت $15.49 لـ NETFLIX.COM · الرصيد $42.18», from
  `card.transaction` (it carries the refreshed balance).
- **Decline alerts** with the strike count, and a low-balance alert below a
  threshold the customer picks.
- **Back to credit**: `withdraw` card dollars into the app's dinar credit at today's
  rate. Mind the spread, and keep at least $1 on the card.
- **Lost / stolen**: freeze at once, terminate automatically when the 24 h window
  allows, and offer a replacement card.
- **Purpose cards** (up to 3): "Subscriptions", "Shopping", a one-off "Trial" card to
  freeze after use.
- **Apple Pay / Google Pay** through the `purpose: wallet` code.
- **Subscriptions view**: group recurring merchants from the feed (Netflix monthly)
  and remind before renewal to top up, which prevents strike declines.
- **Monthly statement PDF**, and a receipt per transaction to share.
- **Bundles with the shelf**: "card + first Netflix month", using the existing
  bundle machinery.
- **Operator side**: console page and Daftar MCP tools (cards issued, wallet
  balance, plan, fees by kind, decline counts), and alerts on low wallet balance,
  plan unpaid, and webhook endpoint disabled.

**Not possible** with this API: spending limits per merchant or category, choosing
the PIN, physical cards, transfers between cards (only via withdraw → recharge),
and declining a 3-D Secure challenge on the customer's behalf (they simply don't
enter the code, or freeze the card).

## 8. Suggested phases

1. **Commercial and compliance**: settle §4.1–4.4 with ScarabPay; get a test key.
2. **Relay core in test mode**: signer, webhook verifier, product/wallet read,
   issue/recharge as orders, card + transaction store. E2E through `/simulate`.
3. **App, web first**: cards page, issue, top-up, details (secure view), activity,
   freeze/terminate, all strings in l10n.
4. **3-D Secure delivery**: FCM web push + service worker, Add-to-Home-Screen
   prompt, in-app live notice, SMS fallback, "not me → freeze", plus a load test of
   the webhook-to-push latency (target < 3 s).
5. **Live pilot**: a live key with the smallest product amounts, staff cards only,
   then a small customer cohort. Watch decline strikes and cross-border fees.
6. **Extras** from §7, Android (`play`/`apk`), then the iOS decision.
