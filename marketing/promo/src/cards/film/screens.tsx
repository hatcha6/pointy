import React from 'react';
import {Img, staticFile} from 'remotion';
import {brand, FONT, PHONE} from '../../theme';

/**
 * The «دفتر كروت» app, rebuilt for the film from the store screenshots in
 * cards/store_listing (iPhone 6.3"). Card art and payment marks are the app's
 * own files. Every element that gets tapped is placed absolutely, so the cue
 * sheet in Film.tsx can aim at it. Sizes are phone points (430 × 932).
 *
 * Numbers reconcile with the live app: Libyana 10 = 10.00, MobiCash fee 0.21,
 * total 10.21 — the same sum the store screenshot shows.
 */

const art = (k: string) => staticFile(`cards/film/${k}.png`);
export const LAVENDER = 'linear-gradient(180deg, #EBDDF0 0%, #F4EEF4 34%, #F8F7F4 62%)';

const Abs: React.FC<{x: number; y: number; w?: number; h?: number; style?: React.CSSProperties; children?: React.ReactNode}> = ({
  x,
  y,
  w,
  h,
  style,
  children,
}) => <div style={{position: 'absolute', left: x, top: y, width: w, height: h, ...style}}>{children}</div>;

const T: React.FC<{size?: number; w?: number; color?: string; style?: React.CSSProperties; children: React.ReactNode}> = ({
  size = 15,
  w = 500,
  color = brand.ink,
  style,
  children,
}) => (
  <div dir="rtl" style={{fontFamily: FONT, fontSize: size, fontWeight: w, color, lineHeight: 1.35, ...style}}>
    {children}
  </div>
);

/** Right-aligned text block whose right edge sits at `right` points from the screen edge. */
const R: React.FC<{y: number; right?: number; children: React.ReactNode}> = ({y, right = 20, children}) => (
  <div style={{position: 'absolute', top: y, right, display: 'flex', flexDirection: 'column', alignItems: 'flex-end'}}>
    {children}
  </div>
);

/** The status-bar clock. The pen film sets it to the small hours. */
export const Clock = React.createContext('9:41');

const StatusBar: React.FC<{dim?: boolean}> = ({dim}) => (
  <div style={{position: 'absolute', top: 18, left: 36, right: 32, display: 'flex', justifyContent: 'space-between', zIndex: 5, opacity: dim ? 0.55 : 1}}>
    <span style={{fontFamily: '-apple-system, system-ui', fontSize: 16, fontWeight: 600, color: brand.ink}}>
      <Clock.Consumer>{(t) => t}</Clock.Consumer>
    </span>
    <span style={{display: 'flex', gap: 6, alignItems: 'center'}}>
      {[6, 9, 12, 15].map((h) => (
        <span key={h} style={{width: 3.5, height: h, background: brand.ink, borderRadius: 1, alignSelf: 'flex-end'}} />
      ))}
      <span style={{width: 25, height: 12, border: `1.5px solid ${brand.ink}`, borderRadius: 4, marginLeft: 4, padding: 1.5, boxSizing: 'border-box'}}>
        <span style={{display: 'block', width: '80%', height: '100%', background: brand.ink, borderRadius: 1.5}} />
      </span>
    </span>
  </div>
);

export const Lockup: React.FC<{size?: number; dark?: boolean}> = ({size = 26, dark}) => (
  <div dir="rtl" style={{display: 'flex', alignItems: 'center', gap: size * 0.3}}>
    <Img src={staticFile('cards/icon.png')} style={{width: size, height: size, borderRadius: size * 0.24}} />
    <span style={{fontFamily: FONT, fontSize: size * 0.72, fontWeight: 700, color: dark ? '#fff' : brand.ink}}>
      دفتر <span style={{color: brand.accentAmber}}>كروت</span>
    </span>
  </div>
);

const Tile: React.FC<{k: string; w: number; h: number; radius?: number; style?: React.CSSProperties}> = ({k, w, h, radius = 18, style}) => (
  <Img
    src={art(k)}
    style={{width: w, height: h, borderRadius: radius, objectFit: 'cover', display: 'block', boxShadow: '0 10px 24px rgba(16,24,40,0.14)', ...style}}
  />
);

// --- Home -------------------------------------------------------------------

export const HOME_TAP = {libyana: {x: 245, y: 430}} as const;

const Chip: React.FC<{label: string; on?: boolean}> = ({label, on}) => (
  <span
    style={{
      fontFamily: FONT,
      fontSize: 13.5,
      fontWeight: 600,
      padding: '7px 15px',
      borderRadius: 999,
      background: on ? brand.primaryContainer : '#fff',
      color: on ? brand.primaryStrong : brand.ink,
      border: `1px solid ${on ? 'transparent' : brand.line}`,
      whiteSpace: 'nowrap',
    }}
  >
    {label}
  </span>
);

const NavItem: React.FC<{label: string; on?: boolean; icon: React.ReactNode}> = ({label, on, icon}) => (
  <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 4, width: 80}}>
    <div style={{width: 46, height: 28, borderRadius: 999, background: on ? brand.primaryContainer : 'transparent', display: 'grid', placeItems: 'center'}}>
      {icon}
    </div>
    <span style={{fontFamily: FONT, fontSize: 11.5, fontWeight: on ? 700 : 500, color: on ? brand.primaryStrong : brand.mutedInk}}>{label}</span>
  </div>
);

const ico = (d: string, c: string = brand.mutedInk) => (
  <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke={c} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    <path d={d} />
  </svg>
);

export const HomeScreen: React.FC<{press?: number}> = ({press = 0}) => (
  <div style={{position: 'absolute', inset: 0, background: brand.page, overflow: 'hidden'}}>
    <StatusBar />
    <R y={62}>
      <Lockup />
    </R>
    <R y={100}>
      <T size={29} w={700}>
        اكتشف الكروت
      </T>
      <T size={13.5} color={brand.mutedInk}>
        كروت الاتصالات والإنترنت والألعاب، تصلك فوراً
      </T>
    </R>
    <Abs x={20} y={176} w={390} h={46} style={{background: '#fff', borderRadius: 14, border: `1px solid ${brand.line}`, display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: 10, padding: '0 14px', boxSizing: 'border-box'}}>
      <T size={13.5} color={brand.mutedInk}>
        ابحث عن كرت: ليبيانا، ببجي، آيتونز…
      </T>
      {ico('M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM21 21l-4.3-4.3')}
    </Abs>
    <div dir="rtl" style={{position: 'absolute', top: 238, right: 20, display: 'flex', gap: 8}}>
      <Chip label="الكل" on />
      <Chip label="الاتصالات" />
      <Chip label="شحن دولي" />
      <Chip label="الإنترنت" />
      <Chip label="الألعاب" />
    </div>
    <R y={296}>
      <T size={18} w={700}>
        الأكثر طلباً
      </T>
    </R>
    <Abs x={80} y={330} style={{transform: `scale(${1 - press * 0.035})`, transformOrigin: '50% 50%'}}>
      <Tile k="libyana" w={330} h={206} radius={22} />
    </Abs>
    <Abs x={-262} y={330}>
      <Tile k="almadar" w={330} h={206} radius={22} />
    </Abs>
    <R y={546}>
      <T size={15} w={700}>
        ليبيانا
      </T>
      <T size={12.5} color={brand.mutedInk}>
        من 5.00 د.ل
      </T>
    </R>
    <R y={612}>
      <T size={18} w={700}>
        الاتصالات
      </T>
    </R>
    <Abs x={20} y={616}>
      <T size={13.5} w={600} color={brand.primaryStrong}>
        عرض الكل
      </T>
    </Abs>
    <Abs x={222} y={648}>
      <Tile k="libyana" w={188} h={118} radius={16} />
    </Abs>
    <Abs x={20} y={648}>
      <Tile k="almadar" w={188} h={118} radius={16} />
    </Abs>
    <R y={774}>
      <T size={14} w={700}>
        ليبيانا
      </T>
    </R>
    <R y={774} right={222}>
      <T size={14} w={700}>
        المدار الجديد
      </T>
    </R>
    <Abs x={0} y={840} w={430} h={92} style={{background: '#fff', borderTop: `1px solid ${brand.line}`, display: 'flex', flexDirection: 'row-reverse', justifyContent: 'space-around', paddingTop: 10, boxSizing: 'border-box'}}>
      <NavItem label="الرئيسية" on icon={ico('M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z', brand.primaryStrong)} />
      <NavItem label="كروتي" icon={ico('M3 7h18v12H3zM3 11h18')} />
      <NavItem label="حسابي" icon={ico('M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0')} />
      <NavItem label="بحث" icon={ico('M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM21 21l-4.3-4.3')} />
    </Abs>
  </div>
);

// --- Brand (Libyana) ----------------------------------------------------------

const AMOUNTS = [5, 10, 30, 40, 100];
const cell = (i: number) => ({x: 288 - (i % 3) * 134, y: 424 + Math.floor(i / 3) * 86});
export const BRAND_TAP = {ten: {x: cell(1).x + 61, y: cell(1).y + 37}, buy: {x: 75, y: 881}} as const;

export const BrandScreen: React.FC<{selected: number; pressBuy?: number}> = ({selected, pressBuy = 0}) => (
  <div style={{position: 'absolute', inset: 0, background: LAVENDER, overflow: 'hidden'}}>
    <StatusBar />
    <Abs x={360} y={58} w={44} h={44} style={{borderRadius: 999, background: '#fff', display: 'grid', placeItems: 'center', boxShadow: '0 2px 8px rgba(16,24,40,0.08)'}}>
      {ico('M9 6l6 6-6 6', brand.ink)}
    </Abs>
    <Abs x={26} y={58} w={44} h={44} style={{borderRadius: 999, background: '#fff', display: 'grid', placeItems: 'center', boxShadow: '0 2px 8px rgba(16,24,40,0.08)'}}>
      {ico('M12 3v12M7 8l5-5 5 5M5 14v6h14v-6', brand.ink)}
    </Abs>
    <Abs x={65} y={112}>
      <Tile k="libyana" w={300} h={188} radius={22} style={{boxShadow: '0 22px 44px rgba(110,40,130,0.30)'}} />
    </Abs>
    <R y={322}>
      <T size={25} w={700}>
        ليبيانا
      </T>
      <T size={13.5} color={brand.mutedInk}>
        تبدأ من 5.00 د.ل
      </T>
    </R>
    <R y={392}>
      <T size={16} w={700}>
        اختر الفئة
      </T>
    </R>
    {AMOUNTS.map((a, i) => {
      const c = cell(i);
      const on = a === selected;
      return (
        <Abs
          key={a}
          x={c.x}
          y={c.y}
          w={122}
          h={74}
          style={{
            background: '#fff',
            borderRadius: 16,
            border: on ? `2px solid ${brand.ink}` : `1px solid ${brand.line}`,
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            justifyContent: 'center',
            boxSizing: 'border-box',
            boxShadow: on ? '0 6px 16px rgba(16,24,40,0.12)' : 'none',
          }}
        >
          <T size={16} w={700}>
            {a} دينار
          </T>
          <T size={13} color={brand.mutedInk}>
            {a}.00 د.ل
          </T>
        </Abs>
      );
    })}
    <Abs x={20} y={604} w={390} h={78} style={{background: '#fff', borderRadius: 18, border: `1px solid ${brand.line}`, padding: '14px 18px', boxSizing: 'border-box'}}>
      <T size={14.5} w={700}>
        طريقة الاستخدام
      </T>
      <T size={12.5} color={brand.mutedInk}>
        اتصل بالرقم 120 متبوعاً بالرقم السري
      </T>
    </Abs>
    <Abs x={0} y={836} w={430} h={96} style={{background: '#fff', borderTop: `1px solid ${brand.line}`}} />
    <R y={852}>
      <T size={19} w={700}>
        {selected}.00 د.ل
      </T>
      <T size={12} color={brand.mutedInk}>
        كرت واحد
      </T>
    </R>
    <Abs x={150} y={858} w={112} h={46} style={{borderRadius: 999, border: `1px solid ${brand.line}`, display: 'flex', alignItems: 'center', justifyContent: 'space-around'}}>
      <T size={20} color={brand.mutedInk}>
        +
      </T>
      <T size={16} w={700}>
        1
      </T>
      <T size={20} color={brand.mutedInk}>
        −
      </T>
    </Abs>
    <Abs
      x={20}
      y={856}
      w={110}
      h={50}
      style={{
        borderRadius: 999,
        background: brand.primary,
        display: 'grid',
        placeItems: 'center',
        transform: `scale(${1 - pressBuy * 0.06})`,
      }}
    >
      <T size={17} w={700} color="#fff">
        اشترِ
      </T>
    </Abs>
  </div>
);

// --- Checkout sheet -------------------------------------------------------------

export const SHEET_TOP = 372;
const METHODS = [
  {k: 'mobicash', name: 'موبي كاش'},
  {k: 'edfali', name: 'إدفع لي'},
  {k: 'moamalat', name: 'البطاقات المصرفية'},
];
export const SHEET_TAP = {mobicash: {x: 215, y: SHEET_TOP + 195}, pay: {x: 215, y: SHEET_TOP + 493}} as const;

const Line: React.FC<{y: number; label: string; value: string; strong?: boolean}> = ({y, label, value, strong}) => (
  <Abs x={22} y={y} w={386} style={{display: 'flex', flexDirection: 'row-reverse', justifyContent: 'space-between', alignItems: 'baseline'}}>
    <T size={strong ? 15.5 : 13.5} w={strong ? 700 : 500} color={strong ? brand.ink : brand.mutedInk}>
      {label}
    </T>
    <T size={strong ? 21 : 14} w={strong ? 700 : 500} color={strong ? brand.ink : brand.mutedInk}>
      {value}
    </T>
  </Abs>
);

export const CheckoutSheet: React.FC<{
  /** 0→1: sheet travel up. */
  rise: number;
  picked: boolean;
  pickPulse?: number;
  pressPay?: number;
  /** 0→1 once the pay button turns into a spinner. */
  paying?: number;
  spin?: number;
}> = ({rise, picked, pickPulse = 0, pressPay = 0, paying = 0, spin = 0}) => (
  <>
    <div style={{position: 'absolute', inset: 0, background: `rgba(16,24,40,${0.42 * rise})`}} />
    <div
      style={{
        position: 'absolute',
        left: 0,
        right: 0,
        top: SHEET_TOP,
        height: PHONE.h - SHEET_TOP,
        background: '#fff',
        borderRadius: '28px 28px 0 0',
        transform: `translateY(${(1 - rise) * (PHONE.h - SHEET_TOP + 20)}px)`,
        boxShadow: '0 -12px 40px rgba(16,24,40,0.18)',
      }}
    >
      <Abs x={193} y={10} w={44} h={5} style={{borderRadius: 3, background: brand.lineStrong}} />
      <R y={28}>
        <T size={21} w={700}>
          إتمام الشراء
        </T>
      </R>
      <Abs x={330} y={72}>
        <Tile k="libyana" w={80} h={50} radius={10} style={{boxShadow: 'none'}} />
      </Abs>
      <R y={76} right={116}>
        <T size={15} w={700}>
          ليبيانا
        </T>
        <T size={12.5} color={brand.mutedInk}>
          10 دينار × 1
        </T>
      </R>
      <R y={140}>
        <T size={13} w={600} color={brand.mutedInk}>
          طريقة الدفع
        </T>
      </R>
      {METHODS.map((m, i) => {
        const on = picked && i === 0;
        const y = 168 + i * 56;
        return (
          <Abs
            key={m.k}
            x={20}
            y={y}
            w={390}
            h={50}
            style={{
              borderRadius: 14,
              border: on ? `2px solid ${brand.primary}` : `1px solid ${brand.line}`,
              background: on ? brand.primaryContainer : '#fff',
              display: 'flex',
              flexDirection: 'row-reverse',
              alignItems: 'center',
              gap: 12,
              padding: '0 14px',
              boxSizing: 'border-box',
              transform: on ? `scale(${1 + pickPulse * 0.025})` : undefined,
            }}
          >
            <Img src={staticFile(`cards/film/${m.k}.png`)} style={{width: 32, height: 32, objectFit: 'contain'}} />
            <T size={15} w={on ? 700 : 500}>
              {m.name}
            </T>
            <span style={{flex: 1}} />
            <span
              style={{
                width: 20,
                height: 20,
                borderRadius: 999,
                border: `2px solid ${on ? brand.primary : brand.lineStrong}`,
                display: 'grid',
                placeItems: 'center',
                boxSizing: 'border-box',
              }}
            >
              {on ? <span style={{width: 10, height: 10, borderRadius: 999, background: brand.primary}} /> : null}
            </span>
          </Abs>
        );
      })}
      <Line y={348} label="السعر" value="10.00 د.ل" />
      <Line y={376} label="رسوم الدفع" value={picked ? '0.21 د.ل' : '—'} />
      <Abs x={22} y={408} w={386} h={1} style={{background: brand.line}} />
      <Line y={420} label="المطلوب دفعه" value={picked ? '10.21 د.ل' : '10.00 د.ل'} strong />
      <Abs
        x={20}
        y={466}
        w={390}
        h={54}
        style={{
          borderRadius: 999,
          background: picked ? brand.primary : brand.lineStrong,
          display: 'grid',
          placeItems: 'center',
          transform: `scale(${1 - pressPay * 0.04})`,
        }}
      >
        {paying > 0 ? (
          <div style={{display: 'flex', alignItems: 'center', gap: 10, opacity: paying}}>
            <span
              style={{
                width: 20,
                height: 20,
                borderRadius: 999,
                border: '2.5px solid rgba(255,255,255,0.35)',
                borderTopColor: '#fff',
                transform: `rotate(${spin}deg)`,
              }}
            />
            <T size={16} w={700} color="#fff">
              جارٍ تأكيد الدفع
            </T>
          </div>
        ) : (
          <T size={17} w={700} color="#fff">
            {picked ? 'ادفع 10.21 د.ل' : 'اختر طريقة الدفع'}
          </T>
        )}
      </Abs>
      <Abs x={0} y={530} w={430}>
        <T size={11} color={brand.mutedInk} style={{textAlign: 'center'}}>
          يتم الدفع عبر بوابة «دفع» الآمنة، ولا نحتفظ ببيانات الدفع.
        </T>
      </Abs>
    </div>
  </>
);

// --- Reveal -------------------------------------------------------------------

export const REVEAL_TAP = {copy: {x: 340, y: 572}, gift: {x: 160, y: 572}} as const;
export const CODE = '4827 1930 5561 2208';

const Action: React.FC<{x: number; label: string; primary?: boolean; press?: number; d: string}> = ({x, label, primary, press = 0, d}) => (
  <Abs x={x - 40} y={544} w={80} style={{display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 8}}>
    <div
      style={{
        width: 56,
        height: 56,
        borderRadius: 999,
        background: primary ? brand.primary : '#fff',
        border: primary ? 'none' : `1px solid ${brand.line}`,
        display: 'grid',
        placeItems: 'center',
        transform: `scale(${1 - press * 0.08})`,
      }}
    >
      {ico(d, primary ? '#fff' : brand.ink)}
    </div>
    <T size={11.5} color={brand.mutedInk}>
      {label}
    </T>
  </Abs>
);

export const RevealScreen: React.FC<{check: number; flip: number; pressCopy?: number; pressGift?: number; toast?: number}> = ({
  check,
  flip,
  pressCopy = 0,
  pressGift = 0,
  toast = 0,
}) => {
  // flip: 0 = card art facing, 1 = the code facing. Swap faces at the midpoint.
  const deg = flip * 180;
  const back = flip >= 0.5;
  return (
    <div style={{position: 'absolute', inset: 0, background: LAVENDER, overflow: 'hidden'}}>
      <StatusBar />
      <Abs x={30} y={62}>
        {ico('M6 6l12 12M18 6L6 18', brand.ink)}
      </Abs>
      <Abs x={183} y={100} w={64} h={64} style={{borderRadius: 999, background: brand.primary, display: 'grid', placeItems: 'center', transform: `scale(${check})`, boxShadow: '0 10px 26px rgba(15,118,110,0.35)'}}>
        <svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round">
          <path d="M5 12.5l4.5 4.5L19 7.5" strokeDasharray="24" strokeDashoffset={24 * (1 - Math.min(1, check * 1.2))} />
        </svg>
      </Abs>
      <Abs x={0} y={180} w={430} style={{opacity: check}}>
        <T size={21} w={700} style={{textAlign: 'center'}}>
          تم الشراء بنجاح
        </T>
        <T size={13} color={brand.mutedInk} style={{textAlign: 'center'}}>
          ليبيانا · 10 دينار
        </T>
      </Abs>
      <div style={{position: 'absolute', left: 35, top: 262, width: 360, height: 226, perspective: 1400}}>
        <div style={{width: '100%', height: '100%', transform: `rotateY(${back ? deg - 180 : deg}deg)`, transformStyle: 'preserve-3d'}}>
          {back ? (
            <div
              style={{
                position: 'absolute',
                inset: 0,
                borderRadius: 22,
                background: 'linear-gradient(135deg, #7A2A8C 0%, #5B1E6B 55%, #3F1450 100%)',
                boxShadow: '0 24px 50px rgba(91,30,107,0.40)',
                overflow: 'hidden',
              }}
            >
              <div style={{position: 'absolute', inset: 0, background: 'radial-gradient(70% 90% at 85% 10%, rgba(255,255,255,0.18), rgba(255,255,255,0) 60%)'}} />
              <R y={20} right={22}>
                <T size={16} w={700} color="#fff">
                  ليبيانا
                </T>
              </R>
              <R y={128} right={22}>
                <T size={12} color="rgba(255,255,255,0.72)">
                  الرقم السري
                </T>
              </R>
              <div dir="ltr" style={{position: 'absolute', left: 22, right: 22, top: 152, textAlign: 'right', fontFamily: FONT, fontSize: 27, fontWeight: 700, color: '#fff', letterSpacing: 1.5, whiteSpace: 'nowrap'}}>
                {CODE}
              </div>
              <div style={{position: 'absolute', right: 22, top: 198, width: 70, height: 4, borderRadius: 2, background: brand.accentAmber}} />
            </div>
          ) : (
            <Tile k="libyana" w={360} h={226} radius={22} style={{boxShadow: '0 24px 50px rgba(91,30,107,0.40)'}} />
          )}
        </div>
      </div>
      <Abs x={0} y={504} w={430} style={{opacity: back ? 1 : 0}}>
        <T size={11.5} color={brand.mutedInk} style={{textAlign: 'center'}}>
          الرقم التسلسلي: LY-00981234
        </T>
      </Abs>
      <div style={{opacity: back ? 1 : 0.3}}>
        <Action x={340} label="نسخ" primary press={pressCopy} d="M9 9h10v10H9zM5 15V5h10" />
        <Action x={250} label="رمز QR" d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2h-2zM18 18h2v2h-2z" />
        <Action x={160} label="أرسلها هدية" press={pressGift} d="M4 10h16v10H4zM3 7h18v3H3zM12 7v13M12 7s-3-4-5-2 2 2 5 2zm0 0s3-4 5-2-2 2-5 2" />
        <Action x={70} label="تحديد كمستخدم" d="M5 12.5l4.5 4.5L19 7.5" />
      </div>
      <Abs x={20} y={640} w={390} h={78} style={{background: '#fff', borderRadius: 18, border: `1px solid ${brand.line}`, padding: '14px 18px', boxSizing: 'border-box'}}>
        <T size={14.5} w={700}>
          طريقة الاستخدام
        </T>
        <T size={12.5} color={brand.mutedInk}>
          اتصل بالرقم 120 متبوعاً بالرقم السري
        </T>
      </Abs>
      <Abs x={95} y={760} w={240} h={44} style={{borderRadius: 999, background: brand.ink, display: 'grid', placeItems: 'center', opacity: toast, transform: `translateY(${(1 - toast) * 14}px)`}}>
        <T size={14} w={600} color="#fff">
          نُسخ الرقم السري
        </T>
      </Abs>
      <Abs x={20} y={856} w={390} h={52} style={{borderRadius: 999, background: brand.primary, display: 'grid', placeItems: 'center'}}>
        <T size={17} w={700} color="#fff">
          تم
        </T>
      </Abs>
    </div>
  );
};
