import React from 'react';
import {AbsoluteFill, Audio, Img, interpolate, Sequence, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {at, on, pulse, spr} from '../../anim';
import {Device} from '../../components/Device';
import {Stage} from '../../components/Stage';
import {Tap} from '../../components/Tap';
import {Reveal} from '../../components/Type';
import {Fonts} from '../../fonts';
import {ease, FONT, stage} from '../../theme';
import type {Format} from '../kit';
import {
  BRAND_TAP,
  BrandScreen,
  CheckoutSheet,
  Clock,
  HOME_TAP,
  HomeScreen,
  Lockup,
  REVEAL_TAP,
  RevealScreen,
  SHEET_TAP,
} from '../film/screens';
import {CallScreen, type CallState} from './CallScreen';
import {ChatScreen, type ChatItem} from './ChatScreen';

/**
 * The pen films (13–15 s): "sell me this pen". Don't describe the product,
 * make the viewer need it, then hand it over. Each variant opens on a need,
 * shares the same purchase (Libyana 10, MobiCash, fee and total on screen),
 * and pays off before the 11 s median watch time.
 *
 * - `call`: «اتصل بأمك الآن.» The call fails for want of credit at 2 a.m.;
 *   buy, dial the code, the call connects.
 * - `cold`: the same story opening mid-failure, on the glitch: a cold open
 *   that tests whether the problem itself stops the thumb faster than the order.
 * - `gift`: the brother messages that his credit ran out; buy, send it as a
 *   gift, he says thanks.
 *
 * One phone stays on screen from the first frame to the end card; scenes change
 * by spinning it half a turn, so each film reads as one continuous moment.
 * Upload all of them to one ad (Meta's flexible format) and let delivery pick.
 */
export type PenVariant = 'call' | 'cold' | 'gift';
export const PEN_FPS = 30;
const WHIP = 14;
const TIME = '2:14';
const END_LEN = 78;

type Cues = ReturnType<typeof cues>;
const cues = (v: PenVariant) => {
  const hook = v === 'cold' ? {fail: -6, cap2: 34, cap3: 64, whip1: 76} : v === 'gift' ? {fail: -999, cap2: 50, cap3: 86, whip1: 98} : {fail: 40, cap2: 44, cap3: 86, whip1: 98};
  const A = hook.whip1 + WHIP / 2; // the app is on screen from here
  const whip2 = A + 177;
  const B = whip2 + WHIP / 2; // back in the call / chat
  const payoff = v === 'gift' ? B + 30 : B + 37; // the call connects / the brother answers
  const endCard = v === 'gift' ? B + 76 : B + 83;
  return {
    ...hook,
    A,
    tapTile: A + 11,
    brandIn: A + 19,
    tap10: A + 37,
    tapBuy: A + 53,
    sheetIn: A + 61,
    tapMobi: A + 77,
    tapPay: A + 97,
    paying: A + 103,
    revealIn: A + 121,
    flip: A + 129,
    tapAction: A + 159,
    whip2,
    B,
    payoff,
    endCard,
    total: endCard + END_LEN,
  };
};
export const penFrames = (v: PenVariant) => cues(v).total;

/**
 * Music: «Deep Urban» (see Film.tsx), kept low under the effects. The drop
 * lands on the card flip, when the code shows.
 */
const MUSIC_DROP = 15.511;
const MUSIC_VOL = 0.32;

/** Sound effects: synthesised by make-sfx.py, no licence to track. */
type Sfx = {at: number; s: string; v?: number};
const sfxFor = (v: PenVariant, c: Cues): Sfx[] => {
  const body: Sfx[] = [
    {at: c.whip1 - 3, s: 'whoosh'},
    ...[c.tapTile, c.tap10, c.tapBuy, c.tapMobi, c.tapPay, c.tapAction].map((at) => ({at, s: 'tap'})),
    {at: c.revealIn + 2, s: 'success'},
    {at: c.flip, s: 'flip'},
    {at: c.whip2 - 3, s: 'whoosh'},
    {at: c.endCard - 6, s: 'swell', v: 0.8},
  ];
  if (v === 'gift') {
    return [
      {at: 0, s: 'message'},
      {at: 26, s: 'message'},
      ...body,
      {at: c.B + 4, s: 'message'},
      {at: c.payoff, s: 'message'},
      {at: c.payoff + 2, s: 'success', v: 0.5},
    ];
  }
  return [
    ...(v === 'call' ? [{at: 0, s: 'ring'}] : []),
    {at: Math.max(0, c.fail), s: 'fail'},
    ...body,
    {at: c.B, s: 'dial'},
    {at: c.B + 14, s: 'credit'},
    {at: c.payoff, s: 'connect'},
  ];
};

const TAP_DUR = 16;
const tapP = (f: number, s: number) => {
  const p = (f - s) / TAP_DUR;
  return p > 0 && p < 1 ? p : 0;
};

/** Deterministic noise in [-1, 1], for the shake. */
const noise = (n: number) => {
  const x = Math.sin(n * 12.9898) * 43758.5453;
  return (x - Math.floor(x)) * 2 - 1;
};

/** A whip: the phone spins half a turn, and the screen swaps while edge-on. */
const whip = (f: number, s: number) => {
  const p = at(f, s, WHIP, ease.inOut);
  return {p, v: Math.sin(Math.PI * p), rot: p < 0.5 ? 160 * p : -160 * (1 - p)};
};

/** A spoken line: words rise out of a mask, the block leaves with a blur. */
const Line: React.FC<{
  text: string;
  start: number;
  end: number;
  top: number;
  size: number;
  accent?: string[];
  accentColor?: string;
}> = ({text, start, end, top, size, accent = [], accentColor = stage.accent}) => {
  const f = useCurrentFrame();
  if (f < start - 40 || f > end + 12) return null;
  const out = at(f, end - 8, 12, ease.inOut);
  return (
    <div
      style={{
        position: 'absolute',
        top,
        left: 50,
        right: 50,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        opacity: 1 - out,
        transform: `translateY(${on(out, 0, -26)}px) scale(${on(out, 1, 0.96)})`,
        filter: out > 0 ? `blur(${out * 8}px)` : undefined,
        textShadow: '0 6px 30px rgba(0,0,0,0.6)',
      }}
    >
      {text.split('\n').map((l, i) => (
        <Reveal key={i} text={l} start={start + i * 9} size={size} accent={accent} accentColor={accentColor} every={2.5} dur={22} align="center" />
      ))}
    </div>
  );
};

/** ١ اختر · ٢ ادفع · ٣ انسخ — the purchase, counted while it happens. */
const Steps: React.FC<{c: Cues; labels: string[]; top: number; size: number}> = ({c, labels, top, size}) => {
  const f = useCurrentFrame();
  const inP = at(f, c.whip1 + 8, 16, ease.expo);
  const out = at(f, c.whip2 - 4, 10, ease.inOut);
  const starts = [c.whip1 + 10, c.sheetIn, c.revealIn];
  const active = f < c.sheetIn ? 0 : f < c.revealIn ? 1 : 2;
  return (
    <div
      dir="rtl"
      style={{
        position: 'absolute',
        top,
        left: 0,
        right: 0,
        display: 'flex',
        justifyContent: 'center',
        gap: size * 0.5,
        opacity: inP * (1 - out),
        transform: `translateY(${(1 - inP) * -30}px)`,
      }}
    >
      {labels.map((s, i) => {
        const lit = at(f, starts[i], 10, ease.expo);
        return (
          <div
            key={s}
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: size * 0.3,
              padding: `${size * 0.22}px ${size * 0.55}px`,
              borderRadius: 999,
              background: i === active ? `rgba(45,212,191,${0.18 * lit})` : 'rgba(255,255,255,0.05)',
              border: `2px solid ${i <= active ? `rgba(45,212,191,${0.3 + 0.6 * lit})` : 'rgba(255,255,255,0.12)'}`,
              transform: `scale(${i === active ? 1 + 0.06 * pulse(f, starts[i], 5, 2, 10) : 1})`,
            }}
          >
            <span
              style={{
                width: size * 1.05,
                height: size * 1.05,
                borderRadius: 999,
                display: 'grid',
                placeItems: 'center',
                background: i <= active ? stage.accent : 'rgba(255,255,255,0.12)',
                color: '#06241F',
                fontFamily: FONT,
                fontSize: size * 0.62,
                fontWeight: 700,
              }}
            >
              {i < active ? '✓' : ['١', '٢', '٣'][i]}
            </span>
            <span style={{fontFamily: FONT, fontSize: size, fontWeight: 700, color: i <= active ? '#fff' : stage.textMuted}}>{s}</span>
          </div>
        );
      })}
    </div>
  );
};

/**
 * The official store badges, unmodified: Apple forbids animating, angling or
 * recolouring its badge, so both only fade in, flat, below the main message.
 * Google's PNG carries 41 px of built-in padding, cropped here to its edge.
 */
const Badges: React.FC<{h: number; opacity: number}> = ({h, opacity}) => {
  const gpScale = h / 168;
  return (
    <div style={{display: 'flex', gap: h * 0.3, alignItems: 'center', justifyContent: 'center', opacity}}>
      <div style={{width: 564 * gpScale, height: h, overflow: 'hidden', position: 'relative'}}>
        <Img src={staticFile('cards/badges/google-play-en.png')} style={{position: 'absolute', left: -41 * gpScale, top: -41 * gpScale, width: 646 * gpScale, height: 250 * gpScale}} />
      </div>
      <Img src={staticFile('cards/badges/app-store.svg')} style={{height: h, width: (h * 119.664) / 40}} />
    </div>
  );
};

const FAN = ['pubg', 'almadar', 'libyana', 'playstation', 'free_fire'];
const End: React.FC<{c: Cues; tall: boolean}> = ({c, tall}) => {
  const f = useCurrentFrame();
  const {fps} = useVideoConfig();
  const mark = spr({frame: f, fps, start: c.endCard + 4, preset: 'calm'});
  const line = at(f, c.endCard + 26, 22, ease.expo);
  const badges = at(f, c.endCard + 34, 18, ease.out);
  return (
    <AbsoluteFill>
      {/* The shelf fans out behind the name: telecom, internet, games, gifts. */}
      <div style={{position: 'absolute', top: tall ? 380 : 250, left: 0, right: 0, height: 300}}>
        {FAN.map((k, i) => {
          const p = spr({frame: f, fps, start: c.endCard + i * 2, preset: 'calm'});
          return (
            <div
              key={k}
              style={{
                position: 'absolute',
                left: '50%',
                top: 0,
                width: tall ? 300 : 260,
                height: tall ? 188 : 163,
                transformOrigin: '50% 260%',
                transform: `translateX(-50%) translateY(${(1 - p) * 120 + Math.sin((f + i * 11) / 20) * 4}px) rotate(${(i - 2) * 13 * p}deg)`,
                opacity: p,
                zIndex: 10 - Math.abs(i - 2),
              }}
            >
              <Img src={staticFile(`cards/film/${k}.png`)} style={{width: '100%', height: '100%', borderRadius: 22, boxShadow: '0 24px 50px rgba(0,0,0,0.6)'}} />
            </div>
          );
        })}
      </div>
      <div style={{position: 'absolute', top: tall ? 800 : 570, left: 0, right: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: tall ? 30 : 20}}>
        <div style={{transform: `scale(${on(mark, 0.85, 1)})`, opacity: mark}}>
          <Lockup size={tall ? 92 : 76} dark />
        </div>
        <Reveal text="كروتك، في ثوانٍ." start={c.endCard + 12} size={tall ? 108 : 90} accent={['ثوانٍ.']} every={3} dur={26} />
        <div dir="rtl" style={{fontFamily: FONT, fontSize: tall ? 32 : 28, fontWeight: 500, color: stage.textMuted, textAlign: 'center', opacity: line, transform: `translateY(${(1 - line) * 14}px)`}}>
          ادفع بموبي كاش أو إدفع لي أو غيرها من وسائل الدفع
        </div>
        <div style={{marginTop: tall ? 26 : 14}}>
          <Badges h={tall ? 96 : 80} opacity={badges} />
        </div>
      </div>
    </AbsoluteFill>
  );
};

const callStateAt = (c: Cues, f: number): {state: CallState; t: number} => {
  if (f < c.fail) return {state: 'dialing', t: f};
  if (f < c.whip2) return {state: 'failed', t: f - c.fail};
  if (f < c.payoff) return {state: 'recharge', t: f - c.B};
  return {state: 'connected', t: f - c.payoff};
};

const chatItems = (c: Cues): ChatItem[] => [
  {kind: 'in', at: -10, text: 'نفد رصيدي وأنا في الطريق'},
  {kind: 'typing', at: 4, until: 26},
  {kind: 'in', at: 26, text: 'أرسل لي كرت ليبيانا من فضلك'},
  {kind: 'gift', at: c.B + 4},
  {kind: 'typing', at: c.B + 14, until: c.payoff},
  {kind: 'in', at: c.payoff, text: 'وصل! شكراً يا أخي'},
];

/** Captions per variant: the need, the hour, the answer, then the payoff. */
const captions = (v: PenVariant, c: Cues, tall: boolean) => {
  const top = tall ? 255 : 46; // Stories/Reels: the top ~250 px sit under the profile row.
  const lower = top + (tall ? 20 : 10);
  const size = tall ? 74 : 60;
  const red = '#FF6B5E';
  const green = '#32D583';
  const hook =
    v === 'call' ? (
      <>
        <Line text="اتصل بأمك الآن." start={-14} end={c.fail + 2} top={top} size={size + 8} accent={['بأمك']} accentColor={stage.accentWarm} />
        <Line text={'رصيدك صفر،\nوالمحلات مغلقة.'} start={c.cap2} end={c.cap3} top={top} size={size} accent={['صفر،']} accentColor={red} />
      </>
    ) : v === 'cold' ? (
      <>
        <Line text="لم تتم المكالمة." start={-10} end={c.cap2} top={top} size={size + 8} accent={['تتم']} accentColor={red} />
        <Line text={'رصيدك صفر،\nوالمحلات مغلقة.'} start={c.cap2} end={c.cap3} top={top} size={size} accent={['صفر،']} accentColor={red} />
      </>
    ) : (
      <>
        <Line text={'أخوك بلا رصيد،\nوينتظرك.'} start={-14} end={c.cap2} top={top} size={size} accent={['رصيد،']} accentColor={stage.accentWarm} />
        <Line text={'الساعة الثانية ليلاً،\nوالمحلات مغلقة.'} start={c.cap2} end={c.cap3} top={top} size={size} accent={['مغلقة.']} accentColor={red} />
      </>
    );
  return (
    <>
      {hook}
      <Line text="الحل في جيبك." start={c.cap3 + 2} end={c.whip1 + 10} top={lower} size={size + 6} accent={['جيبك.']} />
      <Steps c={c} labels={v === 'gift' ? ['اختر', 'ادفع', 'أرسل'] : ['اختر', 'ادفع', 'انسخ']} top={tall ? 275 : 52} size={tall ? 48 : 40} />
      {v === 'gift' ? (
        <>
          <Line text="أرسلها هدية." start={c.whip2 + 6} end={c.payoff} top={lower} size={size} accent={['هدية.']} accentColor={stage.accentWarm} />
          <Line text="ووصلته في ثوانٍ." start={c.payoff + 2} end={c.endCard - 4} top={lower} size={size + 6} accent={['ثوانٍ.']} accentColor={green} />
        </>
      ) : (
        <>
          <Line text="عبّئ رصيدك." start={c.whip2 + 6} end={c.payoff} top={lower} size={size} accent={['رصيدك.']} />
          <Line text="وعادت المكالمة." start={c.payoff + 2} end={c.endCard - 4} top={lower} size={size + 6} accent={['المكالمة.']} accentColor={green} />
        </>
      )}
    </>
  );
};

export const PenFilm: React.FC<{format: Format; variant: PenVariant}> = ({format, variant}) => {
  const f = useCurrentFrame();
  const {fps} = useVideoConfig();
  const tall = format === 'story';
  const c = cues(variant);
  const gift = variant === 'gift';

  // --- Story state -------------------------------------------------------------
  const w1 = whip(f, c.whip1);
  const w2 = whip(f, c.whip2);
  const inApp = f >= c.A && f < c.B;

  const brandIn = at(f, c.brandIn, 14, ease.expo);
  const selected = f >= c.tap10 + 5 ? 10 : 5;
  const sheet = at(f, c.sheetIn, 16, ease.expo);
  const picked = f >= c.tapMobi + 5;
  const paying = at(f, c.paying, 6, ease.out);
  const revealIn = at(f, c.revealIn, 12, ease.expo);
  const check = spr({frame: f, fps, start: c.revealIn + 4, preset: 'pop'});
  const flip = at(f, c.flip, 22, ease.inOut);
  const toast = gift ? 0 : pulse(f, c.tapAction + 6, 6, 12, 6);

  // --- Glitch when the call fails ------------------------------------------------
  const sinceFail = f - c.fail;
  const g = !gift && sinceFail >= 0 && sinceFail < 12 ? 1 - sinceFail / 12 : 0;
  const shakeX = g * noise(f) * 26;
  const shakeY = g * noise(f + 99) * 14;
  const split = g * 9;
  const redGlow = gift ? 0 : at(f, c.fail, 8, ease.out) * (1 - at(f, c.whip1, WHIP, ease.inOut));
  const greenGlow = at(f, c.payoff, 14, ease.out) * (1 - at(f, c.endCard - 6, 14, ease.inOut));

  // --- Camera ------------------------------------------------------------------
  const base = tall ? 1.36 : 1.0;
  const intro = at(f, 0, 44, ease.expo);
  const pushSheet = at(f, c.sheetIn + 4, 26, ease.expo) * (1 - at(f, c.revealIn - 4, 12, ease.inOut));
  const pushCode = at(f, c.flip + 8, 26, ease.expo) * (1 - at(f, c.whip2 - 6, 10, ease.inOut));
  const pushPay = at(f, c.payoff, 30, ease.expo);
  const exit = at(f, c.endCard - 8, 18, ease.in);
  const float = Math.sin(f / 36) * 5;

  const scale = base * (on(intro, 1.18, 1) + g * 0.05 + pushSheet * 0.06 + pushCode * 0.3 + pushPay * 0.04 - w1.v * 0.08 - w2.v * 0.08 - exit * 0.25);
  const restY = tall ? 250 : 170;
  const y = restY + on(intro, 120, 0) + float + shakeY - pushSheet * (tall ? 100 : 66) + pushCode * (tall ? 160 : 120) + exit * 1400;
  const tiltY = w1.rot + w2.rot + Math.sin(f / 50) * 1.2;
  const blur = Math.max(w1.v, w2.v) * 6 + exit * 10;

  const call = callStateAt(c, f);
  const musicFrom = Math.round((MUSIC_DROP - c.flip / PEN_FPS) * PEN_FPS);
  const musicVolume = (fr: number) =>
    interpolate(fr, [0, c.whip1, c.whip1 + 10, c.total - 40, c.total - 2], [MUSIC_VOL * 0.6, MUSIC_VOL * 0.6, MUSIC_VOL, MUSIC_VOL, 0], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });

  return (
    <AbsoluteFill style={{fontFamily: FONT}}>
      <Fonts />
      <Audio src={staticFile('tour/music.mp3')} startFrom={musicFrom} volume={musicVolume} />
      {sfxFor(variant, c).map((s, i) => (
        <Sequence key={i} from={s.at} layout="none">
          <Audio src={staticFile(`cards/sfx/${s.s}.wav`)} volume={s.v ?? 1} />
        </Sequence>
      ))}
      <Stage tone="dual" glow={{x: 50, y: tall ? 42 : 38}}>
        {/* Mood light: red when the call fails, green at the payoff */}
        <AbsoluteFill style={{background: 'radial-gradient(60% 45% at 50% 48%, rgba(240,68,56,0.38) 0%, rgba(0,0,0,0) 70%)', opacity: redGlow}} />
        <AbsoluteFill style={{background: 'radial-gradient(60% 45% at 50% 48%, rgba(50,213,131,0.30) 0%, rgba(0,0,0,0) 70%)', opacity: greenGlow}} />
        <AbsoluteFill style={{background: 'rgba(240,68,56,0.22)', opacity: g * g}} />

        {captions(variant, c, tall)}

        {f < c.endCard + 12 ? (
          <AbsoluteFill
            style={{
              transform: `translate(${shakeX}px, 0)`,
              filter:
                (split > 0 ? `drop-shadow(${split}px 0 0 rgba(255,40,80,0.75)) drop-shadow(${-split}px 0 0 rgba(0,230,255,0.65)) ` : '') +
                (blur > 0.2 ? `blur(${blur}px)` : ''),
              opacity: 1 - exit,
            }}
          >
            <Device scale={scale} y={y} tiltY={tiltY} tiltX={on(intro, 6, 0)} sheen={at(f, c.revealIn, 40, ease.inOut)}>
              <Clock.Provider value={TIME}>
                {inApp ? (
                  <>
                    <HomeScreen press={tapP(f, c.tapTile)} />
                    <div style={{position: 'absolute', inset: 0, transform: `translateX(${(1 - brandIn) * -430}px)`}}>
                      {f >= c.brandIn ? <BrandScreen selected={selected} pressBuy={tapP(f, c.tapBuy)} /> : null}
                    </div>
                    {f >= c.sheetIn && f < c.revealIn + 14 ? (
                      <CheckoutSheet rise={sheet} picked={picked} pickPulse={pulse(f, c.tapMobi + 3, 4, 2, 6)} pressPay={tapP(f, c.tapPay)} paying={paying} spin={(f - c.paying) * 16} />
                    ) : null}
                    {f >= c.revealIn ? (
                      <div style={{position: 'absolute', inset: 0, opacity: revealIn, transform: `scale(${on(revealIn, 1.04, 1)})`}}>
                        <RevealScreen
                          check={check}
                          flip={flip}
                          pressCopy={gift ? 0 : tapP(f, c.tapAction)}
                          pressGift={gift ? tapP(f, c.tapAction) : 0}
                          toast={toast}
                        />
                      </div>
                    ) : null}
                    <Tap {...HOME_TAP.libyana} p={tapP(f, c.tapTile)} />
                    <Tap {...BRAND_TAP.ten} p={tapP(f, c.tap10)} />
                    <Tap {...BRAND_TAP.buy} p={tapP(f, c.tapBuy)} />
                    <Tap {...SHEET_TAP.mobicash} p={tapP(f, c.tapMobi)} />
                    <Tap {...SHEET_TAP.pay} p={tapP(f, c.tapPay)} />
                    <Tap {...(gift ? REVEAL_TAP.gift : REVEAL_TAP.copy)} p={tapP(f, c.tapAction)} />
                  </>
                ) : gift ? (
                  <ChatScreen f={f} items={chatItems(c)} time={TIME} />
                ) : (
                  <CallScreen state={call.state} t={call.t} time={TIME} />
                )}
              </Clock.Provider>
            </Device>
          </AbsoluteFill>
        ) : null}

        {/* Light streak that rides each whip */}
        {[w1, w2].map((w, i) =>
          w.v > 0.01 ? (
            <AbsoluteFill
              key={i}
              style={{
                background: 'linear-gradient(100deg, rgba(255,255,255,0) 40%, rgba(180,255,240,0.22) 50%, rgba(255,255,255,0) 60%)',
                transform: `translateX(${on(w.p, -120, 120)}%)`,
                mixBlendMode: 'screen',
                opacity: w.v,
              }}
            />
          ) : null,
        )}

        {f >= c.endCard - 4 ? <End c={c} tall={tall} /> : null}
      </Stage>
    </AbsoluteFill>
  );
};
