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
| 1 Purchase film (24 s) | `film-purchase-feed-4x5.mp4` | `film-purchase-story-9x16.mp4` |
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
3. **Campaign codes.** Create them in the console under «الحملات» and use each
   one's link as the ad's website URL. Customers are then counted by their first
   paid order, per ad:

| Code | Ad | Link |
| --- | --- | --- |
| `FBSPEED` | 1, 2 | `cards.dftr.ly/go/FBSPEED` |
| `FBGAME` | 3 | `cards.dftr.ly/go/FBGAME` |
| `FBSAFE` | 4 | `cards.dftr.ly/go/FBSAFE` |
| `FBGIFT` | 5 | `cards.dftr.ly/go/FBGIFT` |
| `FBESIM` | 6 | `cards.dftr.ly/go/FBESIM` |

4. **eSIM prices.** Check them the morning the eSIM ad starts. They follow the
   dollar.

## Ad copy

### 1 · Purchase film — the lead ad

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
- On day 8, move the $20 held back to the ad with the lowest cost per first paid
  order (the console's «الحملات» report, not installs).
- Set A to Android because the iPhone app only sells telecom, internet and eSIM.
  An iPhone user who clicks a games ad lands on «على الموقع».

## Organic posts (same art, no spend)

- Day 1: ad 1 (the film), pinned, with the Play link in the page intro.
- Day 3: ad 4. Day 5: ad 3. Day 7: ask «ما الكرت الذي تريد أن نضيفه؟». Day 9: ad 5.
  Day 11: ad 6.
- Answer every comment within the hour. In this market, trust is won in comments.

## The film, shot by shot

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
