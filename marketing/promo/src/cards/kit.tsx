import React from 'react';
import {AbsoluteFill, Img, staticFile} from 'remotion';
import {brand, FONT} from '../theme';
import {Headline, M, Poster, Sub} from '../posters/kit';

/**
 * «دفتر كروت» Facebook campaign (December 2026). Same ground, type and rules as
 * the دفتر posters; the product shown is always a real app screenshot from
 * cards/store_listing, never a redrawn screen.
 */
export type Format = 'feed' | 'story';

export const FORMAT: Record<Format, {w: number; h: number; top: number}> = {
  // 4:5 is the tallest crop the Facebook and Instagram feeds show.
  feed: {w: 1080, h: 1350, top: M},
  // 9:16 for Stories and Reels. The top 250 px sit under the profile row.
  story: {w: 1080, h: 1920, top: 260},
};

/** The cards app's own lockup: icon, «دفتر» in ink, «كروت» in amber. */
export const CardsLockup: React.FC<{size?: number; style?: React.CSSProperties}> = ({size = 64, style}) => (
  <div dir="rtl" style={{display: 'flex', alignItems: 'center', gap: size * 0.3, ...style}}>
    <Img
      src={staticFile('cards/icon.png')}
      style={{width: size, height: size, borderRadius: size * 0.235, boxShadow: '0 8px 20px rgba(16,24,40,0.16)'}}
    />
    <span style={{fontFamily: FONT, fontSize: size * 0.62, fontWeight: 700, color: brand.ink}}>
      دفتر <span style={{color: brand.accentAmber}}>كروت</span>
    </span>
  </div>
);

/**
 * A store screenshot with its own headline cut away: only the handset (and the
 * marks floating round it) is kept, bled off the bottom edge.
 */
const Shot: React.FC<{file: string; cropTop: number; top: number; height: number}> = ({file, cropTop, top, height}) => {
  const scale = 1080 / 1440;
  return (
    <div
      style={{
        position: 'absolute',
        left: 0,
        top,
        width: 1080,
        height,
        overflow: 'hidden',
        WebkitMaskImage: 'linear-gradient(180deg, transparent 0, #000 110px)',
        maskImage: 'linear-gradient(180deg, transparent 0, #000 110px)',
      }}
    >
      <Img
        src={staticFile(`cards/${file}`)}
        style={{position: 'absolute', left: 0, top: -cropTop * scale, width: 1080, height: 2880 * scale}}
      />
    </div>
  );
};

export type AdProps = {
  format: Format;
  title: string;
  accent?: string[];
  sub: string;
  /** A store screenshot under the copy… */
  shot?: {file: string; cropTop: number};
  /** …or an enlarged piece of the interface instead. */
  detail?: React.ReactNode;
};

/** One idea, one object, one line: lockup, headline, sentence, then the product. */
export const CardsAd: React.FC<AdProps> = ({format, title, accent = [], sub, shot, detail}) => {
  const f = FORMAT[format];
  const copyEnd = f.top + (format === 'feed' ? 470 : 500);
  return (
    <Poster tone="paper" glow={{x: 70, y: 18}} warm>
      <AbsoluteFill>
        <div
          style={{
            position: 'absolute',
            top: f.top,
            right: M,
            left: M,
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'flex-end',
          }}
        >
          <CardsLockup style={{marginBottom: 34}} />
          <Headline text={title} tone="paper" size={format === 'feed' ? 92 : 100} accent={accent} />
          <Sub text={sub} tone="paper" size={format === 'feed' ? 34 : 38} maxWidth={888} style={{marginTop: 22}} />
        </div>
        {shot ? <Shot file={shot.file} cropTop={shot.cropTop} top={copyEnd} height={f.h - copyEnd} /> : null}
        {detail ? (
          <div
            style={{
              position: 'absolute',
              top: copyEnd + 40,
              left: 0,
              right: 0,
              bottom: format === 'feed' ? 60 : 360,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            {detail}
          </div>
        ) : null}
      </AbsoluteFill>
    </Poster>
  );
};

/** Digits and Latin set left-to-right inside Arabic lines. */
export const Ltr: React.FC<{children: React.ReactNode}> = ({children}) => (
  <span dir="ltr" style={{unicodeBidi: 'isolate'}}>
    {children}
  </span>
);
