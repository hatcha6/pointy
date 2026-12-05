import React from 'react';
import {Img, staticFile} from 'remotion';
import {FONT} from '../../theme';

/**
 * A messenger chat with the viewer's brother, for the gift version of the pen
 * film. Drawn in the film's own style: not WhatsApp, Messenger or any real
 * app, so the ad never fakes someone else's interface.
 *
 * RTL: the brother's messages sit on the right, the viewer's on the left.
 */
export type ChatItem =
  | {kind: 'in'; at: number; text: string}
  | {kind: 'typing'; at: number; until: number}
  | {kind: 'gift'; at: number};

const BUBBLE_IN = '#243247';
const BUBBLE_OUT = '#0F766E';

const T: React.FC<{size: number; w?: number; color?: string; children: React.ReactNode}> = ({size, w = 500, color = '#fff', children}) => (
  <div dir="rtl" style={{fontFamily: FONT, fontSize: size, fontWeight: w, color, lineHeight: 1.45}}>
    {children}
  </div>
);

/** Pop-in for a bubble: scale from its tail corner, short and firm. */
const popIn = (f: number, at: number) => {
  const p = Math.min(1, Math.max(0, (f - at) / 7));
  const e = 1 - Math.pow(1 - p, 3);
  return {opacity: e, transform: `translateY(${(1 - e) * 14}px) scale(${0.86 + 0.14 * e})`};
};

export const ChatScreen: React.FC<{f: number; items: ChatItem[]; time: string}> = ({f, items, time}) => (
  <div style={{position: 'absolute', inset: 0, overflow: 'hidden', background: 'linear-gradient(180deg, #0E1522 0%, #0A0F18 100%)'}}>
    {/* Status bar */}
    <div style={{position: 'absolute', top: 18, left: 36, right: 32, display: 'flex', justifyContent: 'space-between', zIndex: 5}}>
      <span style={{fontFamily: '-apple-system, system-ui', fontSize: 16, fontWeight: 600, color: '#fff'}}>{time}</span>
      <span style={{width: 25, height: 12, border: '1.5px solid #fff', borderRadius: 4, padding: 1.5, boxSizing: 'border-box'}}>
        <span style={{display: 'block', width: '60%', height: '100%', background: '#fff', borderRadius: 1.5}} />
      </span>
    </div>

    {/* Header */}
    <div dir="rtl" style={{position: 'absolute', top: 58, left: 0, right: 0, height: 70, display: 'flex', alignItems: 'center', gap: 12, padding: '0 20px', borderBottom: '1px solid rgba(255,255,255,0.08)'}}>
      <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="2" strokeLinecap="round">
        <path d="M9 6l6 6-6 6" />
      </svg>
      <div style={{width: 46, height: 46, borderRadius: 999, background: 'linear-gradient(145deg,#4F7CAC,#2C4A6E)', display: 'grid', placeItems: 'center'}}>
        <span style={{fontFamily: FONT, fontSize: 22, fontWeight: 700, color: '#fff'}}>أ</span>
      </div>
      <div>
        <T size={18} w={700}>
          أخي
        </T>
        <T size={12.5} color="#32D583">
          متصل الآن
        </T>
      </div>
    </div>

    {/* Messages */}
    <div style={{position: 'absolute', top: 150, left: 18, right: 18, display: 'flex', flexDirection: 'column', gap: 12}}>
      {items.map((m, i) => {
        if (f < m.at) return null;
        if (m.kind === 'typing') {
          if (f >= m.until) return null;
          return (
            <div key={i} style={{alignSelf: 'flex-end', background: BUBBLE_IN, borderRadius: '20px 20px 6px 20px', padding: '14px 18px', display: 'flex', gap: 6, ...popIn(f, m.at)}}>
              {[0, 1, 2].map((d) => (
                <span key={d} style={{width: 9, height: 9, borderRadius: 9, background: '#fff', opacity: 0.35 + 0.65 * Math.max(0, Math.sin((f - m.at) / 3 - d * 0.9))}} />
              ))}
            </div>
          );
        }
        if (m.kind === 'in') {
          return (
            <div key={i} style={{alignSelf: 'flex-end', maxWidth: 340, background: BUBBLE_IN, borderRadius: '22px 22px 6px 22px', padding: '14px 18px', ...popIn(f, m.at)}}>
              <T size={22} w={600}>{m.text}</T>
            </div>
          );
        }
        return (
          <div key={i} style={{alignSelf: 'flex-start', width: 300, background: BUBBLE_OUT, borderRadius: '20px 20px 20px 6px', padding: 10, boxSizing: 'border-box', ...popIn(f, m.at)}}>
            <Img src={staticFile('cards/film/libyana.png')} style={{width: '100%', height: 175, objectFit: 'cover', borderRadius: 14, display: 'block'}} />
            <div style={{padding: '8px 6px 2px'}}>
              <T size={19} w={700}>
                🎁 هدية: كرت ليبيانا 10 دينار
              </T>
              <T size={15} color="rgba(255,255,255,0.75)">
                من دفتر كروت · اضغط لعرض الرقم السري
              </T>
            </div>
          </div>
        );
      })}
    </div>

    {/* Composer */}
    <div dir="rtl" style={{position: 'absolute', bottom: 34, left: 16, right: 16, height: 52, borderRadius: 999, background: 'rgba(255,255,255,0.07)', display: 'flex', alignItems: 'center', padding: '0 20px'}}>
      <T size={15} color="rgba(255,255,255,0.4)">
        اكتب رسالة
      </T>
    </div>
  </div>
);
