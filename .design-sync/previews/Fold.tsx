import { Fold, Money } from "daftar-admin-console";

export const OpenAndClosed = () => (
  <div className="stack" style={{ gap: 8, maxWidth: 520 }}>
    <Fold summary="تفاصيل الحساب" open>
      <dl className="facts">
        <div className="fact"><dt>المورّد</dt><dd>BN Plus</dd></div>
        <div className="fact"><dt>الرصيد</dt><dd><Money value="18250" /></dd></div>
      </dl>
    </Fold>
    <Fold summary="السجل الكامل (24 حركة)">
      <p>يُبنى المحتوى عند الفتح فقط.</p>
    </Fold>
  </div>
);
