import { Field } from "daftar-admin-console";

export const Form = () => (
  <div className="stack" style={{ gap: 14, maxWidth: 420 }}>
    <Field label="اسم المتجر" htmlFor="shop-name">
      <input id="shop-name" className="input" defaultValue="متجر النور للاتصالات" />
    </Field>
    <Field label="رقم الهاتف" help="يصل عليه رمز الدخول." htmlFor="shop-phone">
      <input id="shop-phone" className="input num" dir="ltr" defaultValue="0912345678" />
    </Field>
    <Field label="الحد الائتماني (د.ل)" error="يجب أن يكون الحد أكبر من صفر." htmlFor="shop-limit">
      <input id="shop-limit" className="input num invalid" defaultValue="0" />
    </Field>
    <Field label="المدينة" htmlFor="shop-city">
      <select id="shop-city" className="input" defaultValue="tripoli">
        <option value="tripoli">طرابلس</option>
        <option value="benghazi">بنغازي</option>
      </select>
    </Field>
  </div>
);
