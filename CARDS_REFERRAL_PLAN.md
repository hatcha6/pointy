# «دفتر كروت» referrals: review of the proposed PRD and a revised plan

Written 2026-12-05. Based on:

- the code as it is on `main`
- live relay data: 217 customer orders from 2026-10-25 to 2026-12-04
- PostHog (last 45 days)
- a web check of store rules, deep-linking tools, research and Libyan context (sources at the end)

Nothing has been built yet.

## 1. Verdict in one paragraph

The idea is sound: a reward that is paid only after a real, profitable, delivered order. But the PRD is sized for a company with thousands of buyers and double-digit margins, and it ignores what we already run.

- **The money does not work.** The proposed 1.5 + 1.5 LYD reward loses money on most first orders we actually see.
- **About two thirds of what it asks for already exists** in the relay and the app.
- **Referrals are not where we leak today.** We lose people at payment.

Recommendation:

- Build a small referral feature on top of the existing campaign, credit and offer machinery.
- Gate the reward on profit actually earned, not on "first order".
- Ship it after the payment leak is fixed.

## 2. What the data says

### 2.1 Our real orders (live relay, test orders excluded)

| | |
|---|---|
| Customers | 85 (24 new in the last 7 days) |
| Customers who bought | 10 |
| Delivered orders | 51, 1,636 LYD, profit 134.4 LYD (**8.2%**) |
| Median first order | about 28 LYD (range 5–330) |
| Repeat buyers | 3 of 10 |
| Largest buyer | 1 web customer: 36 orders, 1,033 LYD (63% of revenue, 86% of profit), all Egyptian telecom top-ups |

Margin by what was sold (profit already net of supplier cost):

| Category | Orders | Margin |
|---|---|---|
| Egyptian telecom (Vodafone, Orange, Etisalat) | 36 | 10.7–11.8% |
| Games (PUBG, GearUP) | 4 | 11–13% |
| eSIM | 1 | 36% |
| Libyan telecom (Almadar, Libyana) | 7 | **2.5–3.0%** |
| Apple / Google Play gift cards | 2 | **0.2–3.5%** |

What this means for the PRD's reward:

- Real Libyan telecom first orders were 5, 10, 20, 30 and 40 LYD. They earned **0.15–1.00 LYD** profit each.
- A 3 LYD double-sided reward loses 2–2.85 LYD on every one of them.
- On a typical 28 LYD dollar card (about 2.8 LYD profit), the same reward roughly breaks even.
- The PRD's worked example assumes a 30 LYD order with 3.95 LYD contribution (13%). We have no product line like that except eSIMs.
- If the customer Dafa fee is switched off (`POINTY_RELAY_CUSTOMER_DAFA_FEE_PERCENT=0`), every margin above drops by about 2 points.

### 2.2 Where people drop off (PostHog, Libya only)

| Step | People |
|---|---|
| Installed | 87 |
| Signed in | 81 |
| Paid at least once | 9 |

- Sign-in converts at 93%. We get people into the app.
- Between sign-in and payment we lose about 89%. The earlier analysis showed the payment step is the hole, mainly Moamalat card failures: 2 of 51 card attempts paid.
- A referral program pours more people into the top of that same funnel. Each new sign-up also costs an OTP SMS.

Fix payment first, or at least in parallel. Otherwise referred friends hit the same wall, and so does the friend who invited them.

### 2.3 Sharing already happens, but earns no credit

- The brand page has a share button (`brand_shared`).
  - In Libya: 10 people shared, 10 times.
  - In the US: 16 people shared 73 times. These are almost certainly reviewers and testers.
- The shared link carries no sign of who shared it. That is the cheapest win available: add the sharer's code to the links people already send.
- «من أين سمعت عنا؟» (where did you hear about us): 6 people said "a friend", 1 of them bought, and spent 0 LYD of real money. Word of mouth exists but is small.

## 3. What we already have (reuse, do not rebuild)

| PRD module | Already in the codebase |
|---|---|
| §4.1–4.2 Codes and links | Campaigns (`control/customer_campaigns.go`): code A–Z 0–9 - _, link `cards.dftr.ly/go/CODE` with clicks counted per platform, App Links / Universal Links, Android Play install referrer read once on first run, typed code with `campaign_code_checked` |
| §4.3 Attribution | First campaign wins, only within 7 days of the account's creation, never changed by the app. Kind `referral` already exists. |
| §5 Invitee discount | Offers (`control/customer_offers.go`): amount or percent, minimum order, cap, scope, uses per customer, total redemptions, a use given back when the order is cancelled, failed, expired or refunded, applied under the same lock that spends credit |
| §9 Ledger | `relay_customer_credit_entries`: append-only, one entry per (order, kind), `reference` keeps adjustments from running twice, operator `actor` and `note` |
| §7.2 Contribution profit | Per-order `profit` = price − supplier cost − Dafa's cut not covered by the customer (built yesterday; see `dafa-topup-fee`) |
| §18 Incrementality | Offers already keep a random holdout group and measure them against it |
| §12 Basic abuse limits | One account per phone, 6 OTP codes per phone per Libyan day, 10 devices per account, operator block, passkey tap on every money action in the console |
| §14 Notifications | FCM push to one customer or a topic, the in-app notice banner, deep links into the app |
| §17 Admin | Console «تطبيق دفتر كروت» (the cards app section): customers, orders, credit adjustments, campaigns page with buyers and spend per campaign |

## 4. Problems the PRD misses (found in our code)

1. **A deleted account comes back as a new customer.**
   - `DeleteCustomer` sets `phone = NULL`. Signing in again with the same number creates a fresh customer, who is "new" for 7 days.
   - That customer can claim a campaign reward again today, and could claim an invitee reward again under the PRD.
   - Fix: the OTP row for the phone survives deletion (it guards the daily limit). Treat a phone whose OTP row is older than the new account as "seen before", so it is not new. No new personal data is kept.
2. **Today's campaign reward is paid at sign-in, not on purchase.** Reusing it unchanged for referrals would pay anyone who can receive an SMS. A referral reward must be a separate, order-triggered path.
3. **Our terms make credit cash-like.** `terms.ar.md` §الرصيد says credit:
   - never expires while the account exists
   - can be cashed out on request
   - comes only from refunds

   Referral credit therefore needs its own bucket. It must not be cashed out, must not be transferred, must expire (60 days is fine), and must be spent first. It also needs its own terms section. This also keeps it clearly promotional and not e-money (§8.6). Today one `kind` per entry and one balance cannot express this.
4. **Books.** Campaign credit is not a separate expense today; once spent it simply shows up as cards-app revenue. Referral rewards and invitee discounts must be booked as a marketing expense (a new tracked expense line next to `cards_app_gateway_fee`). Otherwise the console overstates profit, the same class of bug we just fixed.
5. **iOS shelf.** The iPhone build sells only services (telecom, international top-ups, internet, eSIM). Gift cards and games are `web_only`.
   - A referred iPhone customer's first order is therefore usually Libyan telecom at 2.5–3%.
   - Referral credit must follow the same shelf rules. Apple 3.1.1 makes credit spent on gift cards on iOS a second exposure.
6. **Concentration.** One buyer makes 86% of profit and looks like a reseller or an expat sending top-ups home. A per-referrer cap is not optional. Without one, a reseller can turn their own buyers into "friends" and get paid for customers they would have brought anyway.
7. **The payer is the best local fraud signal, and the PRD does not use it.**
   - Every paid order records the Dafa method and `payer_hint` (wallet phone or card last 4).
   - If the invitee's order is paid from the referrer's own wallet number or card, it is a self-referral, whatever the sign-in phone says.
   - This is stronger than device fingerprints, which Apple 5.1.2 forbids anyway.
8. **Push has no send ledger** (`cards-targeted-push-recommendation`). The PRD's "deduplicated notifications" need that ledger first. The privacy policy also lists no marketing purpose yet.
9. **Copy must be فصحى (standard Arabic), not dialect.** «صديقك يتحصل على» is Libyan dialect; use «يحصل صديقك على». Codes and amounts need their own LTR runs; spaced numbers inside Arabic sentences render reversed on web (known trap).
10. **Codes like `HATEM8K2` put the customer's name in every shared link.** Use random codes from an alphabet without look-alike characters (no 0 O 1 I L). They share the namespace with campaign codes, so the existing unique index already prevents collisions.

## 5. What to cut or change from the PRD

| PRD item | Change | Why |
|---|---|---|
| 1.5 LYD to each side on the first order | **Profit-gated, smaller.** See §6. | Loses money on Libyan telecom and gift cards |
| "Single-order" as the default | **Cumulative profit** as the only mode | Our first orders are small; repeat orders carry the profit |
| Milestones 3/5/10/25/50 | **Drop for now** | 10 buyers in 6 weeks; nobody will reach 3. Add only if a real referrer gets close. |
| Separate campaign engine with JSONB snapshots | Reuse campaigns. Store the reward terms on the referral row when the referral is attributed. | Same goal, about 5% of the code |
| A new `ReferralLedgerEntry` table | New credit kinds in the existing ledger, plus an `expires_at` and `promo` bucket | One ledger, one balance view, books already read it |
| Risk scoring, ring detection, `ReferralRiskEvent` | Three hard rules plus a console review list (§6.4) | At our volume an operator can look at every reward |
| 12 customer endpoints | 2: `GET /v1/customers/me/referral`, plus the code riding on the existing attribution path | |
| Transactional outbox, domain events | Not needed. Rewards are granted by the existing 30 s order reconciler, idempotent by reference `referral:<id>`. | |
| 7-day click-to-registration window | Keep the current rule: 7 days from account creation | We cannot see clicks per device on iOS without fingerprinting (Apple 5.1.2) |
| Chargebacks | Out of scope | Dafa wallets and local cards have no chargeback flow we receive; refunds are ours and already move status to `refunded` |
| Telegram shortcut | WhatsApp, Messenger, Viber, then the OS share sheet | Messenger dominates Libyan reach; Viber is common; no Telegram data found |
| Paid deep-link vendor (Branch, AppsFlyer) | Not needed | We own `/go/` links, App Links and the Play referrer; Firebase Dynamic Links is shut down anyway |

## 6. Revised design

### 6.1 Rules

- **Who can refer:** any customer with at least one delivered, real-money order. This removes empty farm accounts and is the cheapest fraud filter.
- **Code:** one personal code per customer, created on first open of the screen. It is stored as a campaign of kind `referral` owned by that customer, so links, clicks, the Play referrer and the typed code all work unchanged.
- **Who counts as new:** a phone never seen before (see §4.1), attributed within 7 days of account creation, never the referrer's own phone.
- **Invitee benefit:** 1 LYD off one order of 25 LYD or more, within 14 days of sign-up.
  - It is an offer with a single recipient, so the use is given back on failure and the minimum order is enforced.
  - Its scope excludes items whose expected margin is under 5% (local telecom, Apple and Google gift cards). The app says so in one line.
- **Referrer reward:** 1 LYD promotional credit.
  - Granted when the invitee's delivered real-money orders (not paid with promo credit) reach **3 LYD of cumulative profit** within 30 days.
  - Then held for 7 days and still not refunded or reported.
  - The credit expires after 60 days and cannot be cashed out or transferred.
- **Caps:** 10 paid referrals per referrer per month, plus a total monthly budget switch in the console. When either is reached, new referrals still attribute but pay nothing. This is the existing "reward ends, code keeps naming" rule.

Worst case per qualified referral: 2 LYD of cost against at least 3 LYD of profit already earned, so it never goes negative. The invitee discount alone can be lost on someone who never qualifies: 1 LYD against at least 1.25 LYD profit on that order at a 5% floor.

### 6.2 Ledger

- New credit kinds:
  - `referral_reward`: the reward, reference `referral:<attribution id>`
  - `promo_expiry`: the expiry, negative
- New column `expires_at` and a bucket `promo | cash` on the entry.
- Spending takes promo first (earliest expiry first), then cash, under the existing customer lock.
- A refund of an order paid partly with promo credit returns the promo part as promo, with its original expiry.
- Cash-out and the console's balance show cash only; promo is shown separately.

### 6.3 Books and console

- New tracked expense «مكافآت الإحالة» (referral rewards): promo credit spent plus invitee discounts.
- The campaigns page gains a «إحالات» (referrals) view with these columns:
  - referrer
  - invitees
  - qualified
  - profit from invitees
  - rewards paid
  - pending review
- The customer detail page shows who referred them and whom they referred.

### 6.4 Abuse rules (hard, server-side)

1. The invitee's qualifying order was paid from the same `payer_hint` as any order of the referrer. The referral is refused and noted.
2. The referrer and invitee share a device install ID (the app already keeps one for sessions). The reward is held for operator review, not refused, because families share phones.
3. The invitee's orders are refunded or reported within the hold. The reward is not granted. If the credit was already granted and is unspent, a reversing entry is written. If it was spent, the referrer's next reward is reduced.

Every hold lands in the console review list with a passkey-confirmed approve or refuse.

### 6.5 App (an update is needed)

- «حسابي» (my account) gets a «ادعُ صديقاً» (invite a friend) row. It opens a screen that answers three questions in standard Arabic: what my friend gets, what I get, and what my friend must do. It also shows:
  - the code, with a copy button
  - share buttons
  - simple counts: invited, qualified, credit earned
- No list of invitees by name. Only counts and statuses («بانتظار أول طلب» waiting for a first order, «قيد التحقق» under review, «تمت» done).
- Brand share links (the existing button) carry `?r=CODE` for customers who can refer. This needs no new behaviour from the person sharing.
- Sign-in keeps the existing «لديك رمز؟» (have a code?) field as the fallback for iPhones and for Play installs that skipped the link.

### 6.6 Notifications (after the push send ledger exists)

- To the referrer: «حصلت على 1 د.ل» (you got 1 LYD) when the reward is granted, and a reminder 7 days before the credit expires.
- To the invitee: a reminder of the 1 LYD offer once, 3 days before it ends.

Nothing else; at most one push per person per day, shared with order pushes.

### 6.7 Terms and privacy

- New terms section «رصيد العروض» (promotional credit): free, expires, cannot be cashed out or transferred, cannot be bought, may be withdrawn on abuse.
- The privacy policy adds the referral purpose: we link two accounts and tell the referrer only counts and statuses.
- Get a short lawyer check on promotional credit under CBL rules before launch. We found no Libyan rule on it either way.

## 7. Order of work

0. **Payment first.** Moamalat card success, and whether the customer fee test (`CUSTOMER_DAFA_FEE_PERCENT=0`) moves `payment_form_shown → order_paid`. Without this, referrals mostly create disappointed invitees.
1. **Relay:**
   - the "seen before" phone rule (also fixes today's campaign reward)
   - promo credit bucket and expiry
   - referral campaigns per customer
   - qualification in the reconciler
   - books line
   - console referrals view and review list

   Tests on Postgres.
2. **App:** the invite screen, `?r=` on brand links, the reward notice. One store release (iOS review sees an ordinary invite screen; nothing to hide).
3. **Measure for 6–8 weeks.** Measure qualified referrals, profit from invitees, reward cost, and invitees' 30-day repeat rate against non-referred customers who joined in the same weeks. Raise the reward only if referred customers' profit covers it with room to spare.
4. **Only then consider** milestones, richer abuse scoring, or a bigger invitee offer on high-margin categories.

## 8. Web validation

1. **Firebase Dynamic Links shut down on 25 Aug 2025** (firebase.google.com/support/dynamic-links-faq).
   - Branch has no free tier (help.branch.io gives $199/month for Activation Basics).
   - AppsFlyer's free plan is limited and "not suitable for apps with paid activities".
   - Our own `/go/` links plus the Play Install Referrer (free, deterministic only when installed through that exact Play link) plus a typed code remain the right setup.
   - iOS has no install referrer. Reading the pasteboard triggers the "Allow Paste" prompt since iOS 16.
2. **Apple** has no rule against rewarding referrals.
   - 3.2.2 forbids forcing reviews or downloads; it allows rewarding in-app actions.
   - Never reward ratings or reviews.
   - 3.1.1 still requires IAP for digital gift cards. Keep referral credit inside the iOS shelf rules.
   - **Google Play** filters incentivized installs out of rankings but does not remove apps for them. Incentivized ratings are banned.
3. **Research:**
   - Schmitt, Skiera & Van den Bulte (J. Marketing 2011, bank): referred customers were worth at least 16% more and churned about 18% less. The reward was referrer-only.
   - Wolters, Schulze & Gedenk (Marketing Science 2020): bigger rewards bring more but **less profitable** referred customers.

   Both support a small reward. Vendor benchmarks: about 5% of active users share; 3–5% referral conversion.
4. **Fraud:** virtual numbers and gift-card cash-out are the standard attacks. Paying only after a fulfilled order, with a hold and clawback, is standard practice (Revolut's referral terms revoke on reversal). No published standard hold length was found; 7 days covers our report window.
5. **Libya:**
   - Mobile OS share: Android 84–86%, iOS 14–16% (Statcounter 2026).
   - Messenger has the widest reach (NapoleonCat 2025); Viber is common; WhatsApp usage share is not reliably published.
   - The Central Bank of Libya regulates e-wallets. We found no rule on promotional credit.
6. **E-money:** EU and UK definitions hinge on value "issued on receipt of funds". Free credit that cannot be bought, withdrawn or transferred has a strong argument that it is not e-money. Expiry helps the story but is not the legal test. This is inference, so the lawyer check stands.

Not verified: Adjust pricing, Play Install Referrer success rates, messaging-app usage shares in Libya, a standard referral hold length.
