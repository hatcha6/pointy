# «دفتر كروت» — Facebook campaign, December 2026

Budget **$120** (about 1,765 LYD), two weeks. Copy is فصحى. It claims only what
the app does today and leaves out the wallet line, "no fees" (the payment fee is
added on top), payment from Libyana balance (we don't have it) and competitor
names.

What the research of 16 November says, and how this campaign uses it:

- Every competitor says "everything in one app". **We don't.** Each ad sells one
  thing: speed, money back, games, a gift, travel.
- **Nobody advertises a refund.** The audience is nervous (scam warnings, public
  apologies for late orders). Ad 4 is the one nobody else can run.
- **Screen recordings beat brand films**, but a recording of a credit purchase
  looked like free cards. The film rebuilds the real screens and shows the whole
  purchase paid with MobiCash. The caption names MobiCash and Edfali «وغيرها من
  وسائل الدفع», so it never limits the list as methods are added: the fee and the total (10.00 + 0.21 = 10.21) are on
  screen.
- **Contests and wallet credit are standard.** If you want a sign-up reward, make
  a campaign in the console with a cap and a last day, and add the amount to the
  ad text. It isn't in the artwork, so the images keep working without it.

## Files

Render with `node render-cards.mjs` (stills, reels, or both). The output is in
`out/cards/`:

| Ad | Feed 4:5 (1080×1350) | Stories/Reels 9:16 (1080×1920) |
| --- | --- | --- |
| 1 Pen film A «اتصل بأمك الآن» (15 s) | `film-pen-call-feed-4x5.mp4` | `film-pen-call-story-9x16.mp4` |
| 1 Pen film B cold open «لم تتم المكالمة» (14.3 s) | `film-pen-cold-feed-4x5.mp4` | `film-pen-cold-story-9x16.mp4` |
| 1 Pen film C gift «أخوك بلا رصيد» (14.8 s) | `film-pen-gift-feed-4x5.mp4` | `film-pen-gift-story-9x16.mp4` |
| 1b Purchase film (24 s), backup / retargeting | `film-purchase-feed-4x5.mp4` | `film-purchase-story-9x16.mp4` |
| 2 Speed | `speed-feed-4x5.png` | `speed-story-9x16.png` |
| 3 Games | `games-feed-4x5.png` | `games-story-9x16.png` |
| 4 Money back | `refund-feed-4x5.png` | `refund-story-9x16.png` |
| 5 Gift | `gift-feed-4x5.png` | `gift-story-9x16.png` |
| 6 Travel eSIM | `esim-feed-4x5.png` | `esim-story-9x16.png` |

The film is 24 s with music: «Deep Urban» by Eugenio Mininni (Mixkit, free
license that allows online ads, no credit needed). The drop lands on the card
flip. Rendering needs the track at `public/tour/music.mp3` (not committed; see
`marketing/film/README.md`). In each ad, give Facebook both sizes ("placement asset customization").

## Before the first ad goes live

1. **Payment methods.** Dafa rejects Masrafi Pay and Sadad («بوابة الدفع غير
   مفعلة لهذه المساحة»), and Yusr Pay failed too. Get them switched on, or hide
   them in the app. Bank cards (Moamalat) almost never complete. MobiCash works.
2. **Supplier balances.** BN Plus held 91.95 LYD on 30 Nov, so every card over
   that was greyed out. FazerCards held $0.45, and its plan ends on **7 Dec**.
3. **Campaign codes, one per ad.** Create them in the console under «الحملات»
   (kind «إعلان», no reward) and use each one's link as that ad's website URL.
   Never share a code between two ads: the report can only compare what has its
   own code. The column «دفعوا من جيبهم» counts customers whose card was paid
   with real money through Dafa (credit alone doesn't count), and «تكلفة الزبون
   الدافع» divides the campaign's cost by them:

| Code | Ad | Link |
| --- | --- | --- |
| `FBPEN` | 1 · pen film (all three variants in one flexible ad) | `cards.dftr.ly/go/FBPEN` |
| `FBFILM` | 1b · purchase film (the A/B) | `cards.dftr.ly/go/FBFILM` |
| `FBSPEED` | 2 · speed image | `cards.dftr.ly/go/FBSPEED` |
| `FBGAME` | 3 | `cards.dftr.ly/go/FBGAME` |
| `FBSAFE` | 4 | `cards.dftr.ly/go/FBSAFE` |
| `FBGIFT` | 5 | `cards.dftr.ly/go/FBGIFT` |
| `FBESIM` | 6 | `cards.dftr.ly/go/FBESIM` |

   Placements (Facebook feed, Instagram reels, …) share their ad's link, since
   Advantage+ sends one URL everywhere. Ads Manager's «Breakdown → Placement»
   shows clicks and installs by placement; paid orders by placement are not
   measurable, because an iPhone install carries no code (Apple has no deferred
   link). To compare two placements on paid orders, run them as two ads, each
   with its own code (`FBPEN-FB`, `FBPEN-IG`).

   **Every evening**, copy each ad's «Amount spent» from Ads Manager into its
   campaign's «ما كلّفته الحملة حتى الآن» in dinars (dollars × the rate you
   bought them at). The report then shows the cost of each paying customer.

4. **eSIM prices.** Check them the morning the eSIM ad starts. They follow the
   dollar.

## Ad copy

### 1 · Pen film — the lead ad

The "sell me this pen" rule: don't describe the product, make the viewer need
it first. The first frame gives an order («اتصل بأمك الآن»), the call fails for
want of credit at 2 a.m., and only then does the app appear and fix it. Half of
viewers are gone by 11 s, so the code is on screen at 8 s and the call goes
through at 11 s. The film works with the sound off: every beat is on screen.

**Primary text**

> اتصل بأمك الآن… ورصيدك صفر، والساعة الثانية ليلاً، والمحلات مغلقة؟
> افتح دفتر كروت: اختر الكرت، وادفع بموبي كاش أو إدفع لي أو غيرها من وسائل الدفع، وانسخ الرقم السري، وعبّئ رصيدك.
> كروت ليبيانا والمدار والإنترنت والألعاب وبطاقات الهدايا في مكان واحد.
> حمّل التطبيق الآن.

**Headline:** لا يقطع الرصيد مكالمتك. (C: أرسل كرتاً هديةً في لحظة.)
**Description:** ترى الإجمالي قبل أن تدفع.
**Button:** Install now / تثبيت الآن

**Let Facebook do the A/B test.** Put pen films A, B, C and 1b into **one ad**
using the flexible format (Ads Manager: Format → Flexible), each with both
sizes. Meta then shows each person the version it predicts will work and moves
spend to the winners by itself. Rules for reading it:

- Judge on cost per first paid order (the console's «الحملات» report), not on
  3-second views alone: a hook that stops thumbs but doesn't sell is a
  curiosity hook, not a winner.
- After 4 days, Ads Manager → Breakdown → By dynamic creative asset shows
  each video's numbers. Drop any video Meta has given almost no spend; that is
  Meta's verdict.
- The variants test two different things on purpose: A vs B is the same story
  with a different first second (order vs problem); A vs C is a different need
  (yourself vs someone you love). Once a winner is clear, the next round keeps
  its story and tests new first seconds only.

Every pen film has sound effects made in-house (`make-sfx.py`, no licence) over
the music, kept low; the end card carries the official Google Play and App
Store badges (`public/cards/badges/`, unmodified, only faded in, per Apple's
and Google's rules).

### 1b · Purchase film

**Primary text**

> نفد رصيدك والمحلات مغلقة؟
> افتح دفتر كروت، اختر الكرت والفئة، وادفع بموبي كاش أو إدفع لي أو غيرها من وسائل الدفع، والرقم السري أمامك فوراً.
> كروت ليبيانا والمدار والإنترنت والألعاب وبطاقات الهدايا في مكان واحد.
> حمّل التطبيق الآن.

**Headline:** كروتك، في ثوانٍ.
**Description:** ترى الإجمالي قبل أن تدفع.
**Button:** Install now / تثبيت الآن

### 2 · Speed (image)

> اختر الكرت. ادفع. انسخ الرقم.
> كروت الاتصالات والإنترنت والألعاب وبطاقات الهدايا، والرقم السري يظهر لك فور الدفع.
> تسجيل الدخول برقم هاتفك فقط.
> حمّل دفتر كروت الآن.

**Headline:** كروتك، في ثوانٍ.  **Button:** Install now

### 3 · Games

> لا تدع الرصيد يوقف الجولة.
> شدات ببجي وجواهر فري فاير، وبطاقات بلايستيشن وإكس بوكس وستيم، تدفع ثمنها بوسيلتك الليبية والكود يصلك فوراً.
> اطلبها من التطبيق أو من cards.dftr.ly.

**Headline:** اشحن لعبتك وارجع إلى الجولة.  **Button:** Shop now / تسوّق الآن
**Destination:** `cards.dftr.ly/go/FBGAME`. Send this one to the website: game
cards don't sell inside the iPhone app.

### 4 · Money back

> دفعت ولم يصلك الكرت؟ هذا ما يحدث عندنا.
> إن تعذّر الكرت لأي سبب، يعود المبلغ كاملاً إلى رصيدك في التطبيق، وتشتري به أي كرت آخر.
> وكروتك محفوظة في حسابك، تعود إليها متى شئت.
> دفتر كروت. مالك في أمان.

**Headline:** إن تعذّر الكرت، عاد مالك.  **Button:** Install now

### 5 · Gift

> أخوك انتهى رصيده؟ صديقك يريد شدات ببجي؟
> اشترِ الكرت من دفتر كروت وأرسله هديةً برسالة، أو اعرضه رمزَ QR ليمسحه.
> الرقم السري أمامك فور الدفع.

**Headline:** أرسل كرتاً هديةً في لحظة.  **Button:** Install now

### 6 · Travel eSIM

> مسافر؟ لا تبحث عن شريحة في المطار.
> اشترِ شريحة eSIM من دفتر كروت قبل سفرك، وثبّتها بلمسة واحدة، وتصلك الإنترنت فور وصولك.
> • أكثر من 200 وجهة
> • تركيا تبدأ من 9 د.ل، وأوروبا (33 دولة) من 13 د.ل
> • ادفع بوسيلتك الليبية
> تأكد أولاً أن هاتفك يدعم الشريحة الإلكترونية، والتطبيق يخبرك بذلك.

**Headline:** سافر متصلاً من أول لحظة.  **Button:** Shop now
Prices as the live shelf showed them on 1 Dec 2026.

## How to spend $120

| Ad set | Audience | Ads | Budget |
| --- | --- | --- | --- |
| A · Install | Libya, 18–40, **Android only**, Advantage+ placements | 1 and 2 (film + image) | $50 |
| B · Gamers | Libya, 16–30, interests PUBG Mobile, Free Fire, PlayStation, all devices | 3 | $25 |
| C · Trust | Libya, 18–45, Android | 4 and 5 | $15 |
| D · Travel | Libya, 22–55, interests travel, Turkey, Tunisia, Egypt, Umrah | 6 | $10 |
| Held | for week two | the best one | $20 |

- Let A run 4 days before judging it.
- After **$15 spent with no first paid order**, pause that ad.
- On day 8, move the $20 held back to the ad with the lowest «تكلفة الزبون
  الدافع» in the console's «الحملات» report (not installs, not «اشتروا»).
- Set A to Android because the iPhone app only sells telecom, internet and eSIM.
  An iPhone user who clicks a games ad lands on «على الموقع».

## Organic posts (same art, no spend)

- Day 1: ad 1 (pen film A), pinned, with the Play link in the page intro.
- Day 3: ad 4. Day 5: ad 3. Day 7: ask «ما الكرت الذي تريد أن نضيفه؟». Day 9: ad 5.
  Day 11: ad 6.
- Answer every comment within the hour. In this market, trust is won in comments.

## The pen films, shot by shot

B (cold) opens on the failure itself (glitch at frame 0, «لم تتم المكالمة.»)
and runs the same story 0.7 s sooner. C (gift) opens on a chat: the brother's
«نفد رصيدي وأنا في الطريق», typing, «أرسل لي كرت ليبيانا من فضلك»; the
purchase ends on «أرسلها هدية» and he replies «وصل! شكراً يا أخي» at 11 s.
The chat is drawn in our own style, not as WhatsApp or Messenger.

A (call) is built in `src/cards/pen/` (`CallScreen.tsx` = the call, drawn in our own style,
not a copy of a phone maker's or Libyana's screen, since Meta rejects ads that
fake system UI; `PenFilm.tsx` = the cue sheet). 30 fps, 450 frames. One phone
stays on screen from the first frame to the end card. Scenes change by spinning
it half a turn with a light streak, so it reads as one continuous moment.

| Time | Shot |
| --- | --- |
| 0–1.3 s | First frame already moving: the phone close up, calling «أمي», rings pulsing. «اتصل بأمك الآن.» |
| 1.3–3.3 s | The call fails: RGB-split glitch, shake, red light. «لم تتم المكالمة: رصيدك لا يكفي», 0.00 د.ل, clock 2:14. «رصيدك صفر، والمحلات مغلقة.» |
| 2.9–3.7 s | «الحل في جيبك.» The phone spins into the app. |
| 3.7–9.4 s | Steps ١ اختر · ٢ ادفع · ٣ انسخ light up as it happens: Libyana, 10 دينار, اشترِ, موبي كاش (fee 0.21, total 10.21), ادفع, the card flips to the code on the music drop (7.8 s), نسخ. |
| 9.4–10.9 s | Spin back to the call. «عبّئ رصيدك.» 120 and the code type in; «تمت تعبئة رصيدك: 10.00 د.ل». |
| 10.9–12.4 s | Green light, the call connects, a voice waveform. «وعادت المكالمة.» |
| 12.4–15 s | The shelf fans out, the logo, «كروتك، في ثوانٍ.», the payment line with «وغيرها من وسائل الدفع», and where to get the app. |

## The purchase film, shot by shot

Built in `src/cards/film/` (`screens.tsx` = the app's screens rebuilt from the
store screenshots, `Film.tsx` = the cue sheet). 30 fps, 720 frames.

| Time | Shot |
| --- | --- |
| 0–2.3 s | «نفد رصيدك؟ والساعة متأخرة، والمحلات مغلقة.» A Libyana card drifts in the dark. |
| 2.1–5 s | The phone rises into frame on the home screen. «اختر كرتك.» Tap Libyana. |
| 5–8 s | The Libyana page slides in. Tap 10 دينار, the price changes to 10.00, tap «اشترِ». |
| 8–12.8 s | The checkout sheet slides up with no method chosen. «وادفع بموبي كاش وإدفع لي وغيرها من وسائل الدفع.» Tap موبي كاش, the fee 0.21 and total 10.21 appear, tap «ادفع 10.21 د.ل», then «جارٍ تأكيد الدفع». |
| 12.8–17 s | «تم الشراء بنجاح». The card flips to show the code and the camera pushes in. «والرقم السري أمامك فوراً.» Tap نسخ, then «نُسخ الرقم السري». |
| 17.3–20.4 s | The shelf sweeps past: Libyana, Almadar, PUBG, PlayStation, LTT, Free Fire, Netflix. «اتصالات، إنترنت، ألعاب، وبطاقات هدايا.» |
| 20.4–24 s | End card: the logo, «كروتك، في ثوانٍ.», and where to get the app. |

The MobiCash OTP step is left out to keep the pace. The code on the card is the
same fake one the store screenshots use.
