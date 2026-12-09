import { ProfitCell } from "daftar-admin-console";

export const Cases = () => (
  <dl className="facts" style={{ maxWidth: 360 }}>
    <div className="fact"><dt>ربح</dt><dd><ProfitCell value={1.25} of={9.6} /></dd></div>
    <div className="fact"><dt>خسارة</dt><dd><ProfitCell value={-0.4} of={19.2} /></dd></div>
    <div className="fact"><dt>بلا أساس</dt><dd><ProfitCell value={3} /></dd></div>
    <div className="fact"><dt>غير معروف</dt><dd><ProfitCell /></dd></div>
  </dl>
);
