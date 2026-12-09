import { Button } from "daftar-admin-console";
import { Plus, Wallet, Trash2, RefreshCw, Download } from "lucide-react";

export const Variants = () => (
  <div className="row" style={{ gap: 8, flexWrap: "wrap" }}>
    <Button variant="primary" icon={<Plus />}>إضافة متجر</Button>
    <Button variant="money" icon={<Wallet />}>شحن المحفظة</Button>
    <Button icon={<Download />}>تصدير</Button>
    <Button variant="ghost">إلغاء</Button>
    <Button variant="danger" icon={<Trash2 />}>حذف</Button>
  </div>
);

export const Sizes = () => (
  <div className="row" style={{ gap: 8, alignItems: "center" }}>
    <Button size="sm" variant="primary">حفظ</Button>
    <Button variant="primary">حفظ</Button>
    <Button size="lg" variant="primary">حفظ</Button>
  </div>
);

export const States = () => (
  <div className="row" style={{ gap: 8, alignItems: "center" }}>
    <Button variant="primary" loading>جارٍ الحفظ</Button>
    <Button variant="money" disabled>تأكيد الشحن</Button>
    <Button icon={<RefreshCw />} aria-label="تحديث" />
  </div>
);

export const Block = () => (
  <div style={{ maxWidth: 360 }}>
    <Button variant="money" size="lg" block icon={<Wallet />}>تأكيد شحن 500 د.ل</Button>
  </div>
);
