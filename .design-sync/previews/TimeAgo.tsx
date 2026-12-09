import { TimeAgo } from "daftar-admin-console";

const at = (minutes: number) => new Date(Date.now() - minutes * 60000).toISOString();

export const Relative = () => (
  <dl className="facts" style={{ maxWidth: 360 }}>
    <div className="fact"><dt>آخر بيع</dt><dd><TimeAgo value={at(0)} /></dd></div>
    <div className="fact"><dt>آخر اتصال</dt><dd><TimeAgo value={at(12)} /></dd></div>
    <div className="fact"><dt>آخر تحديث</dt><dd><TimeAgo value={at(60 * 5)} /></dd></div>
    <div className="fact"><dt>أُنشئ</dt><dd><TimeAgo value={at(60 * 24 * 9)} /></dd></div>
    <div className="fact"><dt>لم يحدث</dt><dd><TimeAgo value={null} /></dd></div>
  </dl>
);
