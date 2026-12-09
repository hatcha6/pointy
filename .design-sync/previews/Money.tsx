import { Money } from "daftar-admin-console";

export const Amounts = () => (
  <dl className="facts" style={{ maxWidth: 360 }}>
    <div className="fact"><dt>رصيد المتجر</dt><dd><Money value="3185.750" /></dd></div>
    <div className="fact"><dt>رصيد المورّد</dt><dd><Money value="1240.5" currency="USD" /></dd></div>
    <div className="fact"><dt>غير معروف</dt><dd><Money value={null} /></dd></div>
  </dl>
);

export const Signed = () => (
  <div className="stack" style={{ gap: 6 }}>
    <Money value="250" signed />
    <Money value="-75.5" signed />
    <Money value="0" signed />
  </div>
);
