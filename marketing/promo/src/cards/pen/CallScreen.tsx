import React from 'react';
import {FONT} from '../../theme';
import {CODE} from '../film/screens';

/**
 * The phone call the pen film is about. Drawn in the film's own style, not as
 * a copy of any phone maker's or carrier's screen: Meta rejects ads that fake
 * system UI, and the ad must never look like a message from Libyana.
 *
 * States, in story order: dialing → failed (no credit) → recharge (the code is
 * dialled, the credit lands) → connected.
 */
export type CallState = 'dialing' | 'failed' | 'recharge' | 'connected';

const RED = '#F04438';
const GREEN = '#32D583';

const T: React.FC<{size: number; w?: number; color?: string; style?: React.CSSProperties; children: React.ReactNode}> = ({
  size,
  w = 500,
  color = '#fff',
  style,
  children,
}) => (
  <div dir="rtl" style={{fontFamily: FONT, fontSize: size, fontWeight: w, color, lineHeight: 1.35, textAlign: 'center', ...style}}>
    {children}
  </div>
);

const Bar: React.FC<{time: string}> = ({time}) => (
  <div style={{position: 'absolute', top: 18, left: 36, right: 32, display: 'flex', justifyContent: 'space-between', zIndex: 5}}>
    <span style={{fontFamily: '-apple-system, system-ui', fontSize: 16, fontWeight: 600, color: '#fff'}}>{time}</span>
    <span style={{display: 'flex', gap: 6, alignItems: 'center'}}>
      {[6, 9, 12, 15].map((h) => (
        <span key={h} style={{width: 3.5, height: h, background: '#fff', borderRadius: 1, alignSelf: 'flex-end'}} />
      ))}
      <span style={{width: 25, height: 12, border: '1.5px solid #fff', borderRadius: 4, marginLeft: 4, padding: 1.5, boxSizing: 'border-box'}}>
        <span style={{display: 'block', width: '22%', height: '100%', background: RED, borderRadius: 1.5}} />
      </span>
    </span>
  </div>
);

const Round: React.FC<{color: string; size?: number; children: React.ReactNode; label?: string}> = ({color, size = 72, children, label}) => (
  <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10}}>
    <div style={{width: size, height: size, borderRadius: 999, background: color, display: 'grid', placeItems: 'center'}}>{children}</div>
    {label ? <T size={12.5} color="rgba(255,255,255,0.7)">{label}</T> : null}
  </div>
);

const icon = (d: string, c = '#fff', s = 28) => (
  <svg width={s} height={s} viewBox="0 0 24 24" fill="none" stroke={c} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    <path d={d} />
  </svg>
);
const HANGUP = 'M3 15.5c5-5 13-5 18 0l-2.5 2.5-3-1.5v-2.5c-2.5-1-4.5-1-7 0V16.5l-3 1.5z';
const MIC = 'M12 3a3 3 0 0 0-3 3v6a3 3 0 0 0 6 0V6a3 3 0 0 0-3-3zM5 11a7 7 0 0 0 14 0M12 18v3';
const SPEAKER = 'M4 9v6h4l5 4V5L8 9zM16 9a4 4 0 0 1 0 6M19 6a8 8 0 0 1 0 12';

export const CallScreen: React.FC<{
  state: CallState;
  /** Frames since this state began: drives the rings, typing and timer. */
  t: number;
  time: string;
}> = ({state, t, time}) => {
  const failed = state === 'failed';
  const connected = state === 'connected';
  const recharge = state === 'recharge';
  const typed = Math.min(CODE.length, Math.max(0, Math.floor(t * 1.6)));
  const credited = recharge && typed >= CODE.length ? Math.min(1, (t - CODE.length / 1.6 - 2) / 6) : 0;

  return (
    <div
      style={{
        position: 'absolute',
        inset: 0,
        overflow: 'hidden',
        background: failed
          ? 'radial-gradient(90% 60% at 50% 30%, #3A1216 0%, #12090C 70%)'
          : connected
            ? 'radial-gradient(90% 60% at 50% 30%, #0E3B32 0%, #071512 70%)'
            : 'radial-gradient(90% 60% at 50% 30%, #1E2A3D 0%, #0A0F18 70%)',
      }}
    >
      <Bar time={time} />

      {/* Avatar and the rings that pulse while it rings */}
      <div style={{position: 'absolute', top: 150, left: 0, right: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 18}}>
        <div style={{position: 'relative', width: 132, height: 132}}>
          {state === 'dialing' || connected
            ? [0, 1, 2].map((i) => {
                const p = ((t + i * 14) % 42) / 42;
                return (
                  <div
                    key={i}
                    style={{
                      position: 'absolute',
                      inset: -p * 70,
                      borderRadius: 999,
                      border: `2px solid ${connected ? GREEN : 'rgba(255,255,255,0.8)'}`,
                      opacity: (1 - p) * 0.45,
                    }}
                  />
                );
              })
            : null}
          <div
            style={{
              position: 'absolute',
              inset: 0,
              borderRadius: 999,
              background: failed ? 'linear-gradient(145deg,#7A2A2F,#4A1418)' : 'linear-gradient(145deg,#C98A3B,#8C5A1E)',
              display: 'grid',
              placeItems: 'center',
              boxShadow: '0 16px 40px rgba(0,0,0,0.45)',
            }}
          >
            <span style={{fontFamily: FONT, fontSize: 60, fontWeight: 700, color: '#fff'}}>أ</span>
          </div>
        </div>
        <T size={40} w={700}>
          أمي
        </T>
        {state === 'dialing' ? (
          <T size={17} color="rgba(255,255,255,0.65)">
            {'جارٍ الاتصال' + '.'.repeat(1 + (Math.floor(t / 8) % 3))}
          </T>
        ) : null}
        {connected ? (
          <T size={19} w={600} color={GREEN} style={{fontVariantNumeric: 'tabular-nums'}}>
            {`00:0${Math.min(9, 1 + Math.floor(t / 30))}`}
          </T>
        ) : null}
      </div>

      {/* Failed: the reason, in the film's own words */}
      {failed ? (
        <div style={{position: 'absolute', top: 430, left: 30, right: 30, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 14}}>
          <div style={{padding: '14px 22px', borderRadius: 18, background: 'rgba(240,68,56,0.16)', border: `1.5px solid ${RED}`}}>
            <T size={19} w={700} color="#FDA29B">
              لم تتم المكالمة: رصيدك لا يكفي
            </T>
          </div>
          <T size={16} color="rgba(255,255,255,0.6)">
            الرصيد الحالي
          </T>
          <T size={54} w={700} color={RED} style={{fontVariantNumeric: 'tabular-nums'}}>
            0.00 د.ل
          </T>
        </div>
      ) : null}

      {/* Recharge: the code from the app is dialled, then the credit lands */}
      {recharge ? (
        <div style={{position: 'absolute', top: 430, left: 24, right: 24, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 16}}>
          <T size={15} color="rgba(255,255,255,0.6)">
            تعبئة الرصيد: 120 ثم الرقم السري
          </T>
          <div dir="ltr" style={{fontFamily: FONT, fontSize: 28, fontWeight: 700, color: '#fff', letterSpacing: 1, whiteSpace: 'nowrap'}}>
            {'120 ' + CODE.slice(0, typed)}
            <span style={{opacity: Math.floor(t / 6) % 2 ? 0 : 1, color: GREEN}}>|</span>
          </div>
          <div
            style={{
              marginTop: 10,
              padding: '14px 24px',
              borderRadius: 18,
              background: 'rgba(50,213,131,0.14)',
              border: `1.5px solid ${GREEN}`,
              opacity: credited,
              transform: `translateY(${(1 - credited) * 16}px) scale(${0.94 + credited * 0.06})`,
            }}
          >
            <T size={20} w={700} color={GREEN}>
              تمت تعبئة رصيدك: 10.00 د.ل
            </T>
          </div>
        </div>
      ) : null}

      {/* Connected: a voice waveform */}
      {connected ? (
        <div style={{position: 'absolute', top: 480, left: 0, right: 0, display: 'flex', justifyContent: 'center', alignItems: 'center', gap: 7, height: 80}}>
          {Array.from({length: 15}, (_, i) => {
            const h = 10 + Math.abs(Math.sin(t / 4 + i * 0.9) * Math.cos(t / 9 + i * 0.4)) * 62;
            return <span key={i} style={{width: 6, height: h, borderRadius: 3, background: GREEN, opacity: 0.85}} />;
          })}
        </div>
      ) : null}

      {/* Controls */}
      <div style={{position: 'absolute', bottom: 92, left: 0, right: 0, display: 'flex', justifyContent: 'center', gap: 54, alignItems: 'flex-end'}}>
        {connected ? <Round color="rgba(255,255,255,0.14)" label="مكبر الصوت">{icon(SPEAKER)}</Round> : null}
        <Round color={RED} size={80}>
          {icon(HANGUP, '#fff', 34)}
        </Round>
        {connected ? <Round color="rgba(255,255,255,0.14)" label="كتم">{icon(MIC)}</Round> : null}
      </div>
    </div>
  );
};
