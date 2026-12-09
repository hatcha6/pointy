import { Badge } from "daftar-admin-console";

export const Tones = () => (
  <div className="row" style={{ gap: 8, flexWrap: "wrap" }}>
    <Badge>مسودة</Badge>
    <Badge tone="success">مدفوع</Badge>
    <Badge tone="warning">بانتظار الدفع</Badge>
    <Badge tone="danger">فشل</Badge>
    <Badge tone="info">قيد التنفيذ</Badge>
    <Badge tone="money">آجل</Badge>
    <Badge tone="outline">BN Plus</Badge>
  </div>
);

export const WithDot = () => (
  <div className="row" style={{ gap: 8 }}>
    <Badge tone="success" dot>متصل</Badge>
    <Badge tone="warning" dot>بطيء</Badge>
    <Badge tone="danger" dot>غير متصل</Badge>
  </div>
);
