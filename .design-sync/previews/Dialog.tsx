import { Dialog, Button, Field } from "daftar-admin-console";
import { Wallet } from "lucide-react";

export const MoneyForm = () => (
  <Dialog
    open
    onClose={() => {}}
    title="شحن محفظة المتجر"
    subtitle="متجر النور للاتصالات — طرابلس"
    icon={<Wallet />}
    iconTone="money"
    footer={
      <>
        <Button variant="ghost">إلغاء</Button>
        <Button variant="money">تأكيد الشحن</Button>
      </>
    }
  >
    <div className="stack" style={{ gap: 14 }}>
      <Field label="المبلغ (د.ل)" help="يُضاف إلى رصيد المتجر فور التأكيد.">
        <input className="input num" defaultValue="500" inputMode="decimal" />
      </Field>
      <Field label="ملاحظة">
        <input className="input" placeholder="مثلاً: دفعة نقدية في المكتب" />
      </Field>
    </div>
  </Dialog>
);
