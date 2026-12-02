import React from 'react';
import {brand, FONT} from '../theme';
import {Detail} from '../posters/kit';
import {CardsAd, Format, Ltr} from './kit';

/**
 * The five campaign ads. Copy is فصحى and claims only what the app does today.
 * Prices are left off the artwork on purpose: dollar and eSIM prices move with
 * the rate, and an image outlives the day it was made. Prices go in the ad text.
 */

export const SpeedAd: React.FC<{format: Format}> = ({format}) => (
  <CardsAd
    format={format}
    title={'كروتك،\nفي ثوانٍ.'}
    accent={['ثوانٍ.']}
    sub={'اتصالات وإنترنت وألعاب وبطاقات هدايا،\nوالرقم السري أمامك فوراً.'}
    shot={{file: '01_hero.png', cropTop: 940}}
  />
);

export const GamesAd: React.FC<{format: Format}> = ({format}) => (
  <CardsAd
    format={format}
    title={'اشحن لعبتك\nوارجع إلى الجولة.'}
    accent={['الجولة.']}
    sub={'ببجي وفري فاير وبلايستيشن وإكس بوكس وستيم،\nوالكود يصلك فوراً.'}
    shot={{file: '02_games.png', cropTop: 940}}
  />
);

export const GiftAd: React.FC<{format: Format}> = ({format}) => (
  <CardsAd
    format={format}
    title={'أرسل كرتاً\nهديةً في لحظة.'}
    accent={['هديةً']}
    sub={'اشترِ الكرت، ثم أرسله برسالة\nأو اعرضه رمزَ QR لمن تحب.'}
    // The feed is shorter: drop to the code and the send buttons.
    shot={{file: '04_reveal.png', cropTop: format === 'feed' ? 1420 : 940}}
  />
);

export const EsimAd: React.FC<{format: Format}> = ({format}) => (
  <CardsAd
    format={format}
    title={'سافر متصلاً\nمن أول لحظة.'}
    accent={['لحظة.']}
    sub={'شرائح eSIM لأكثر من 200 وجهة،\nتثبّتها قبل السفر بلمسة واحدة.'}
    shot={{file: '07_esim.png', cropTop: 940}}
  />
);

/** A row of the refund, as the account screen states it. 30.00 in, 30.00 back. */
const Row: React.FC<{label: string; value: string; strong?: boolean; color?: string}> = ({label, value, strong, color}) => (
  <div style={{display: 'flex', justifyContent: 'space-between', alignItems: 'baseline', padding: '18px 0'}}>
    <span style={{fontSize: strong ? 34 : 30, fontWeight: strong ? 700 : 500, color: strong ? brand.ink : brand.mutedInk}}>
      {label}
    </span>
    <span style={{fontSize: strong ? 40 : 30, fontWeight: 700, color: color ?? brand.ink}}>
      <Ltr>{value}</Ltr> د.ل
    </span>
  </div>
);

export const RefundAd: React.FC<{format: Format}> = ({format}) => (
  <CardsAd
    format={format}
    title={'إن تعذّر الكرت،\nعاد مالك.'}
    accent={['مالك.']}
    sub={'يعود المبلغ كاملاً إلى رصيدك في التطبيق،\nوتشتري به أي كرت آخر.'}
    detail={
      <Detail width={780} style={{boxShadow: '0 2px 4px rgba(16,24,40,0.06), 0 30px 70px rgba(16,24,40,0.18)'}}>
        <div style={{fontFamily: FONT, display: 'flex', flexDirection: 'column'}}>
          <div style={{display: 'flex', justifyContent: 'space-between', alignItems: 'center', paddingBottom: 18}}>
            <span style={{fontSize: 34, fontWeight: 700}}>ليبيانا · 30 دينار</span>
            <span
              style={{
                fontSize: 26,
                fontWeight: 600,
                color: brand.warning,
                background: brand.amberContainer,
                borderRadius: 999,
                padding: '8px 20px',
              }}
            >
              تعذّر التنفيذ
            </span>
          </div>
          <div style={{height: 1, background: brand.line}} />
          <Row label="دفعت" value="30.00" />
          <Row label="أُعيد إلى رصيدك" value="30.00" color={brand.primaryStrong} />
          <div style={{height: 1, background: brand.line}} />
          <Row label="رصيدك الآن" value="30.00" strong color={brand.primaryStrong} />
        </div>
      </Detail>
    }
  />
);
