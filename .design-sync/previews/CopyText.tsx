import { CopyText } from "daftar-admin-console";

export const Code = () => (
  <dl className="facts" style={{ maxWidth: 420 }}>
    <div className="fact"><dt>رقم الطلب</dt><dd><CopyText value="ORD-2026-118734" /></dd></div>
    <div className="fact"><dt>معرّف المتجر</dt><dd><CopyText value="shp_7f3a91c2" label="نسخ المعرّف" /></dd></div>
    <div className="fact"><dt>الهاتف</dt><dd><CopyText value="0912345678" display={<span className="num">091 234 5678</span>} /></dd></div>
  </dl>
);
