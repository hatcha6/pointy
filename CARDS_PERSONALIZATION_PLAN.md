# «دفتر كروت» — behavioral traits & personalization plan

Started 2026-12-07. Goal: know *what kind of buyer* each customer is, not only
whether they bought, and build the base for personalizing what each one sees
and receives.

## Where we were

`relay/internal/segments` already places every customer in one RFM segment
(champions … lost). It measures recency against each customer's own rhythm,
and segment offers carry holdouts. That tells us **where** a customer stands.
It does not tell us **how** they buy.

## Phase 1 — built (relay)

`relay/internal/traits` (pure, unit-tested) reads every **checkout attempt**,
not only delivered orders. Paid, refunded, cancelled and expired checkouts all
count, over the last 180 days:

| Trait | Reads |
|---|---|
| Rhythm | Median gap between purchase days, its spread (MAD), regularity (1 − CV), next due date, days late. Overdue = later than 2× their own spread. |
| Brand focus / variety | Top brand's share; normalized Shannon entropy; brands tried for the first time in the last 60 days. |
| Interests | Category groups: games, connectivity, digital, travel (eSIM), bundles. |
| Deal response | Share of orders touched by an offer or discount, **shrunk** toward the base (Beta prior, 4 orders' weight). |
| Checkout hesitation | Share of settled checkouts never paid (shrunk); median minutes from checkout to payment. |
| Payment mix | Methods; share paid wholly by app credit. |
| Trust damage | Refunds; *burned* = the last paid order gave no card and none came since. |
| Ticket | Median order ÷ the base's median. Used to choose what to show, never to label a customer's finances. |
| Time | Libyan dayparts; weekend (Fri/Sat) share. |
| Buying for others | Distinct recipient accounts. Accounts are kept only as a one-way fingerprint (`RecipientFingerprint`), never the number itself. |
| Source | Campaign code, «من أين سمعت عنا؟» answer. |

**Personas** are not exclusive. Each one carries the figures that earned it:
burned, overdue, hesitant, routine, deal_seeker, brand_loyal, explorer, gamer,
connected, traveler, provider, possible_reseller, big_ticket, credit_user,
night_owl. A trait is not read below its evidence minimum: 3 orders for mix
traits, 3 gaps for regularity, 3 settled checkouts for hesitation, 3 visits
for overdue.

**Recommender** (`traits.Recommender`) ranks brands in this order:

1. "again": the customer's own brands, recency-weighted with a 60-day half-life.
2. "together": item-to-item lift, needing at least 2 shared customers.
3. "popular": the last 30 days, which also covers cold start.

The caller can filter picks to the app build's shelf.

**API.** All of it is computed in the cached segmentation pass, so nothing is stored yet:

- `GET /v1/customers/admin/traits` — how many customers hold each persona, how many of them are reachable, and their segments.
- `GET /v1/customers/admin/customers?persona=a,b`, which combines with `rfm=`. Each list row carries `personas`.
- `GET /v1/customers/admin/customers/{id}` adds `traits` and `for_you`.

## Next phases (not built)

2. ~~Console UI~~ **built 2026-12-07.** Changes:
   - A «السلوك» column and filter on the customer list.
   - Persona chips on a customer's header.
   - A «السلوك» tab with each persona's why and what to do, the figures behind them, and the «ما يُعرض له أولاً» ranking.
   - A «سلوك الزبائن» page (`/cards/personas`).

   Files: `console-ui/src/lib/personas.ts`, `components/cards/{PersonaBadges,CustomerBehavior}.tsx`, `pages/cards/Personas.tsx`.
3. **Daily snapshots.** Add `relay_customer_trait_snapshots(customer_id, day, version, traits jsonb)`, append-only. This lets us see who moved between personas and segments, roll back a bad rule change, and later supply training labels.
4. **Personal shelf in the app.** Add `GET /v1/customers/me/for-you`, filtered to the channel's shelf, and show a «لك» row on the home screen. Measure it against a holdout.
5. ~~Next-best-action rules~~ **built 2026-12-07 (relay + console; every rule starts off).**
   - **Push log** (`relay_customer_pushes`, migration 60): one row per customer per push, whatever sent it. Pushes are tagged transactional, service, marketing or manual.
   - **Weekly cap:** at most `POINTY_RELAY_CUSTOMER_MARKETING_PUSH_CAP` marketing pushes (default 2; 0 means no cap) per customer per 7 days. This counts audiences, offer notices and nudges together. Order endings, report replies, eSIM levels, the unpaid reminder and an operator writing to one customer are never capped.
   - **At their hour:** an audience notification can wait for each customer's dominant daypart: morning 10, afternoon 14, evening 19, night 20 (Libya time), plus a per-customer spread of under 30 minutes. A minute worker (`CustomerScheduledPushes`) claims each queued push once and re-reads the cap at send time.
   - **Nudges** (`internal/relay/customer_nudges.go`, worker every 15 minutes, 10:00–21:00 only). Each rule is off, shadow (recorded, never sent) or live. Live holds 10% out at random. There is a 14-day cooldown per rule per customer. The console shows the 3-day purchase rate for sent, held and shadow. Changing a mode needs a passkey step-up.
     - `usual_again`: overdue AND (routine OR brand_loyal). It names their top brand, if their channel sells it.
     - `new_on_shelf`: explorer. It names a brand that is new against the catalog of 7+ days ago, in their interests, not bought before, and sellable on their channel.
     - Never sent to hesitant or burned customers. The message names the brand only, never a persona or habit.
   - **Follow-up queues** (`/cards/follow-ups`), all handled by a person:
     - burned: handled until their next refund.
     - resellers: handled for 30 days.
     - hesitant: handled for 30 days; shown with the latest Dafa payment errors.
6. ~~Persona audiences~~ **built 2026-12-07.**
   - Notifications and offers take `personas`, ANDed with `segments` (either alone is fine). The log names them as `segments:a;personas:x`.
   - Offers spare `routine` and `brand_loyal` by default (`spare`, `spared` in the terms JSON; no migration).
   - `POST /v1/customers/admin/audience` counts an audience before anything is sent: reachable, under the cap, spared.
   - The Claude connector has persona filters on `cards_customers`, plus `cards_personas` and `cards_followups`.
   - **Before sending persona-targeted marketing or turning a nudge live, the privacy policy must name personalization** (see Guardrails).
7. **Engagement inputs.** Push opens (with a Beta-smoothed open rate, used to throttle) and the browse-to-buy ratio from PostHog. These come in through a scheduled export, never in the request path.
8. **Predictive models**, once there are several hundred repeat buyers. BG/NBD or Pareto/NBD for P(alive), Gamma-Gamma for expected value (PyMC-Marketing `clv`; `lifetimes` is unmaintained). Fit weekly offline, with holdout calibration before any number reaches the console.

## Guardrails

- Never infer gender, religion, health or financial distress, and never show a persona to the customer.
- Payment-method choice reflects access to banking as much as trust, so it is not read as a trait of character.
- Deal response depends on how many offers a customer was shown. Normalize by exposure once phase 3 records who was offered what.
- Libya's liquidity shocks move everyone at once. A rise in "overdue" across the whole base is drift, not churn.
- Libya's Electronic Transactions Law 6/2022 asks for consent to personal data collection. The privacy policy must name personalization before phases 4–6 ship.

## Sources

- Klaviyo predictive analytics (CLV, expected next order, data minimums): https://help.klaviyo.com/hc/en-gb/articles/360020919731
- Optimove micro-segments (lifecycle stage, then behavioral layers): https://academy.optimove.com/hc/en-us/articles/8663478004637-How-Optimove-Segments-Your-Customers
- Segment Unify computed traits & predictions: https://www.twilio.com/docs/segment/unify/traits/computed-traits
- Shopify predicted spend tier: https://help.shopify.com/en/manual/customers/customer-segmentation/predicted-spend-tier
- PyMC-Marketing BG/NBD & Gamma-Gamma: https://pymc-marketing.readthedocs.io/en/stable/notebooks/clv/bg_nbd.html
- Braze predictive churn & leakage: https://www.braze.com/docs/user_guide/brazeai/predictive_churn
- Psychological targeting risks (Matz et al., PNAS 2017): https://pmc.ncbi.nlm.nih.gov/articles/PMC5715760
- MENA payment-failure abandonment (Checkout.com 2024): https://www.checkout.com/newsroom/checkout-coms-4th-annual-mena-report-finds-cash-on-delivery-usage-halved-amongst-maturing-digital-economy
- Libya bank-card shift (Al-Monitor 2024): https://www.al-monitor.com/originals/2024/12/cash-crunch-pushes-libyans-bank-cards-despite-hurdles
- Libya data protection (DLA Piper): https://www.dlapiperdataprotection.com/index.html?c=LY&t=law
