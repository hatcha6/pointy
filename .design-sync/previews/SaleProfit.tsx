import { SaleProfit } from "daftar-admin-console";

export const Sales = () => (
  <dl className="facts" style={{ maxWidth: 360 }}>
    <div className="fact"><dt>بطاقة ليبيانا 10</dt><dd><SaleProfit profit="0.400" cost="9.600" /></dd></div>
    <div className="fact"><dt>شحن المدار 20</dt><dd><SaleProfit profit="-0.150" cost="19.800" /></dd></div>
    <div className="fact"><dt>لم يُحسب بعد</dt><dd><SaleProfit /></dd></div>
  </dl>
);
