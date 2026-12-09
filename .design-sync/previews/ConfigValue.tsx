import { ConfigValue } from "daftar-admin-console";

export const Kinds = () => (
  <dl className="facts" style={{ maxWidth: 480 }}>
    <div className="fact"><dt>نعم/لا</dt><dd><ConfigValue value={true} /></dd></div>
    <div className="fact"><dt>رقم</dt><dd><ConfigValue value={30} /></dd></div>
    <div className="fact"><dt>نص لاتيني</dt><dd><ConfigValue value="https://relay.dftr.ly" /></dd></div>
    <div className="fact"><dt>نص عربي</dt><dd><ConfigValue value="طرابلس" /></dd></div>
    <div className="fact"><dt>قائمة</dt><dd><ConfigValue value={["sadad", "tadawul"]} /></dd></div>
    <div className="fact"><dt>فارغ</dt><dd><ConfigValue value={null} /></dd></div>
  </dl>
);
