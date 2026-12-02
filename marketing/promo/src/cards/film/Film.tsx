import React from 'react';
import {AbsoluteFill, Audio, Img, interpolate, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {at, on, pulse, spr} from '../../anim';
import {Device} from '../../components/Device';
import {Stage} from '../../components/Stage';
import {Tap} from '../../components/Tap';
import {Reveal, Sub} from '../../components/Type';
import {Fonts} from '../../fonts';
import {ease, FONT, PHONE, stage} from '../../theme';
import type {Format} from '../kit';
import {
  BRAND_TAP,
  BrandScreen,
  CheckoutSheet,
  HOME_TAP,
  HomeScreen,
  Lockup,
  REVEAL_TAP,
  RevealScreen,
  SHEET_TAP,
} from './screens';

/**
 * «كروتك، في ثوانٍ» — the cards-app purchase film.
 *
 * Night, no credit left, shops closed. Open the app, pick Libyana 10, pay with
 * MobiCash (fee shown, 10.00 + 0.21 = 10.21), and the code is there. Then the
 * shelf, then the name. Paid with a real payment method from start to finish:
 * the film never shows store credit, so it never looks like free cards.
 */
export const FILM_FPS = 30;

const C = {
  hookOut: 70,
  deviceIn: 64,
  cap1: 92,
  tapTile: 134,
  brandIn: 150,
  tap10: 190,
  tapBuy: 226,
  sheetIn: 240,
  cap2: 248,
  tapMobi: 280,
  tapPay: 330,
  paying: 338,
  revealIn: 384,
  cap3: 392,
  flip: 414,
  tapCopy: 474,
  deviceOut: 516,
  montage: 520,
  endCard: 612,
  total: 720,
} as const;
export const FILM_FRAMES = C.total;

/**
 * Music: «Deep Urban» (Mixkit Stock Music Free License, online ads allowed; see
 * marketing/film/README.md). Its drop is at 15.511 s; starting the track 1.711 s
 * in lands the drop on the card flip (frame 414 = 13.8 s), when the code shows.
 * Not committed: download it to public/tour/music.mp3.
 */
const MUSIC_DROP = 15.511;
const MUSIC_FROM = Math.round((MUSIC_DROP - C.flip / FILM_FPS) * FILM_FPS);
const musicVolume = (f: number) =>
  interpolate(f, [0, 8, C.total - 50, C.total - 2], [0, 0.85, 0.85, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});

const TAP_DUR = 18;
const tapP = (f: number, s: number) => {
  const p = (f - s) / TAP_DUR;
  return p > 0 && p < 1 ? p : 0;
};


/** Narration: one Reveal per written line (Reveal wraps on spaces, not on \n), leaving as one block. */
const Lines: React.FC<{text: string; start: number; end?: number; top: number; size: number; accent?: string[]}> = ({text, start, end, top, size, accent = []}) => {
  const f = useCurrentFrame();
  const out = end === undefined ? 0 : at(f, end, 18, ease.inOut);
  return (
    <div
      style={{
        position: 'absolute',
        top,
        left: 60,
        right: 60,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        opacity: 1 - out,
        transform: `translateY(${on(out, 0, -30)}px)`,
        filter: out > 0 ? `blur(${out * 8}px)` : undefined,
      }}
    >
      {text.split('\n').map((line, i) => (
        <Reveal key={i} text={line} start={start + i * 7} size={size} accent={accent} align="center" />
      ))}
    </div>
  );
};

/** Hook: the moment the film is about. Two beats, then the phone arrives. */
const Hook: React.FC<{tall: boolean}> = ({tall}) => {
  const f = useCurrentFrame();
  const out = at(f, C.hookOut - 14, 18, ease.inOut);
  const float = Math.sin(f / 22) * 10;
  return (
    <AbsoluteFill style={{opacity: 1 - out, filter: out > 0 ? `blur(${out * 10}px)` : undefined}}>
      <div
        style={{
          position: 'absolute',
          left: '50%',
          top: tall ? 1240 : 900,
          width: 520,
          height: 325,
          transform: `translate(-50%, ${float}px) perspective(1600px) rotateX(18deg) rotateZ(-8deg)`,
          opacity: 0.55 * at(f, 6, 30),
          filter: 'blur(1.5px) saturate(0.8)',
        }}
      >
        <Img src={staticFile('cards/film/libyana.png')} style={{width: '100%', height: '100%', borderRadius: 30, boxShadow: '0 40px 90px rgba(0,0,0,0.7)'}} />
      </div>
      <div style={{position: 'absolute', top: tall ? 560 : 330, left: 0, right: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 26}}>
        <Reveal text="نفد رصيدك؟" start={4} size={tall ? 124 : 108} accent={['رصيدك؟']} align="center" />
        <Sub text="والساعة متأخرة، والمحلات مغلقة." start={22} size={tall ? 44 : 40} align="center" />
      </div>
    </AbsoluteFill>
  );
};

/** The shelf, flying past in a shallow arc. */
const TILES = ['libyana', 'almadar', 'pubg', 'playstation', 'ltt', 'free_fire', 'netflix'];
const Montage: React.FC<{tall: boolean}> = ({tall}) => {
  const f = useCurrentFrame();
  const local = f - C.montage;
  const inP = at(f, C.montage, 26, ease.expo);
  const out = at(f, C.endCard - 10, 16, ease.inOut);
  const shift = on(at(f, C.montage, C.endCard - C.montage, ease.out), 520, -520);
  const y = tall ? 1130 : 820;
  return (
    <AbsoluteFill style={{opacity: inP * (1 - out)}}>
      <Lines text={'اتصالات، إنترنت، ألعاب،\nوبطاقات هدايا.'} accent={['ألعاب،']} start={C.montage + 4} top={tall ? 330 : 120} size={tall ? 66 : 58} />
      {TILES.map((k, i) => {
        const x = (i - 3) * 330 + shift;
        const d = Math.abs(x);
        const enter = at(f, C.montage + i * 3, 30, ease.expo);
        return (
          <div
            key={k}
            style={{
              position: 'absolute',
              left: '50%',
              top: y,
              width: 400,
              height: 250,
              zIndex: 100 - Math.round(d / 10),
              transform: `translate(-50%, -50%) translateX(${x}px) translateY(${(1 - enter) * 160 + Math.sin((local + i * 9) / 16) * 8}px) perspective(1800px) rotateY(${-x / 26}deg) scale(${1.08 - d / 2400})`,
              opacity: enter,
            }}
          >
            <Img src={staticFile(`cards/film/${k}.png`)} style={{width: '100%', height: '100%', borderRadius: 28, boxShadow: '0 30px 70px rgba(0,0,0,0.65)'}} />
          </div>
        );
      })}
    </AbsoluteFill>
  );
};

const End: React.FC<{tall: boolean}> = ({tall}) => {
  const f = useCurrentFrame();
  const {fps} = useVideoConfig();
  const mark = spr({frame: f, fps, start: C.endCard, preset: 'calm'});
  const sig = at(f, C.endCard + 40, 30, ease.expo);
  return (
    <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', gap: 44}}>
      <div style={{transform: `scale(${on(mark, 0.8, 1)})`, opacity: mark}}>
        <Lockup size={tall ? 110 : 92} dark />
      </div>
      <div style={{position: 'relative', height: tall ? 330 : 280, width: '100%'}}>
        <Lines text={'كروتك،\nفي ثوانٍ.'} start={C.endCard + 14} top={0} size={tall ? 120 : 100} accent={['ثوانٍ.']} />
      </div>
      <div dir="rtl" style={{fontFamily: FONT, fontSize: tall ? 38 : 34, fontWeight: 500, color: stage.textMuted, textAlign: 'center', lineHeight: 1.6, opacity: sig, transform: `translateY(${(1 - sig) * 16}px)`}}>
        {'حمّل دفتر كروت من ⁦Google Play⁩ و⁦App Store⁩'}
        <br />
        {'أو اطلب من ⁦cards.dftr.ly⁩'}
      </div>
    </AbsoluteFill>
  );
};

export const CardsFilm: React.FC<{format: Format}> = ({format}) => {
  const f = useCurrentFrame();
  const {fps} = useVideoConfig();
  const tall = format === 'story';

  // --- Screen state, all from the cue sheet ---------------------------------
  const brandIn = at(f, C.brandIn, 20, ease.expo);
  const selected = f >= C.tap10 + 6 ? 10 : 5;
  const sheet = at(f, C.sheetIn, 22, ease.expo);
  const picked = f >= C.tapMobi + 6;
  const paying = at(f, C.paying, 8, ease.out);
  const revealIn = at(f, C.revealIn, 18, ease.expo);
  const check = spr({frame: f, fps, start: C.revealIn + 6, preset: 'pop'});
  const flip = at(f, C.flip, 30, ease.inOut);
  const toast = pulse(f, C.tapCopy + 8, 8, 26, 10);

  // --- Camera ---------------------------------------------------------------
  const rise = spr({frame: f, fps, start: C.deviceIn, preset: 'calm'});
  const exit = at(f, C.deviceOut, 22, ease.in);
  const pushSheet = at(f, C.sheetIn + 10, 40, ease.expo) * (1 - at(f, C.revealIn - 6, 18, ease.inOut));
  const pushCode = at(f, C.flip + 20, 40, ease.expo) * (1 - at(f, C.deviceOut - 20, 20, ease.inOut));
  const float = Math.sin(f / 40) * 6;

  const base = tall ? 1.36 : 1.0;
  const scale = base * (on(rise, 0.86, 1) + pushSheet * 0.06 + pushCode * 0.34);
  const restY = tall ? 210 : 175;
  // Pushing in, the frame drifts to keep the subject (sheet, then code) centred.
  const y = on(rise, 1500, restY) + float - pushSheet * (tall ? 110 : 70) + pushCode * (tall ? 170 : 130) + exit * 1500;
  const tiltY = on(rise, -14, 0) + Math.sin(f / 50) * 1.4;
  const tiltX = on(rise, 12, 0);

  const showDevice = f >= C.deviceIn && f < C.deviceOut + 24;

  return (
    <AbsoluteFill style={{fontFamily: FONT}}>
      <Fonts />
      <Audio src={staticFile('tour/music.mp3')} startFrom={MUSIC_FROM} volume={musicVolume} />
      <Stage tone="dual" glow={{x: 50, y: tall ? 40 : 36}}>
        {f < C.hookOut + 4 ? <Hook tall={tall} /> : null}

        {f >= C.cap1 && f < C.cap2 ? (
          <Lines text="اختر كرتك." accent={['كرتك.']} start={C.cap1} end={C.cap2 - 22} top={tall ? 170 : 60} size={tall ? 72 : 60} />
        ) : null}
        {f >= C.cap2 && f < C.cap3 ? (
          <Lines text={'وادفع بموبي كاش وإدفع لي\nوغيرها من وسائل الدفع.'} accent={['بموبي', 'كاش', 'إدفع', 'لي']} start={C.cap2} end={C.cap3 - 22} top={tall ? 150 : 50} size={tall ? 68 : 54} />
        ) : null}
        {f >= C.cap3 && f < C.montage ? (
          <Lines text={'والرقم السري\nأمامك فوراً.'} accent={['فوراً.']} start={C.cap3} end={C.deviceOut - 4} top={tall ? 150 : 50} size={tall ? 68 : 54} />
        ) : null}

        {showDevice ? (
          <Device scale={scale} y={y} tiltY={tiltY} tiltX={tiltX} sheen={at(f, C.deviceIn + 20, 50, ease.inOut)}>
            <HomeScreen press={tapP(f, C.tapTile)} />
            <div style={{position: 'absolute', inset: 0, transform: `translateX(${(1 - brandIn) * -PHONE.w}px)`, boxShadow: brandIn > 0 && brandIn < 1 ? '20px 0 40px rgba(0,0,0,0.18)' : undefined}}>
              {f >= C.brandIn ? <BrandScreen selected={selected} pressBuy={tapP(f, C.tapBuy)} /> : null}
            </div>
            {f >= C.sheetIn && f < C.revealIn + 20 ? (
              <CheckoutSheet rise={sheet} picked={picked} pickPulse={pulse(f, C.tapMobi + 4, 5, 2, 8)} pressPay={tapP(f, C.tapPay)} paying={paying} spin={(f - C.paying) * 14} />
            ) : null}
            {f >= C.revealIn ? (
              <div style={{position: 'absolute', inset: 0, opacity: revealIn, transform: `scale(${on(revealIn, 1.04, 1)})`}}>
                <RevealScreen check={check} flip={flip} pressCopy={tapP(f, C.tapCopy)} toast={toast} />
              </div>
            ) : null}
            <Tap {...HOME_TAP.libyana} p={tapP(f, C.tapTile)} />
            <Tap {...BRAND_TAP.ten} p={tapP(f, C.tap10)} />
            <Tap {...BRAND_TAP.buy} p={tapP(f, C.tapBuy)} />
            <Tap {...SHEET_TAP.mobicash} p={tapP(f, C.tapMobi)} />
            <Tap {...SHEET_TAP.pay} p={tapP(f, C.tapPay)} />
            <Tap {...REVEAL_TAP.copy} p={tapP(f, C.tapCopy)} />
          </Device>
        ) : null}

        {f >= C.montage && f < C.endCard + 10 ? <Montage tall={tall} /> : null}
        {f >= C.endCard ? <End tall={tall} /> : null}
      </Stage>
    </AbsoluteFill>
  );
};
