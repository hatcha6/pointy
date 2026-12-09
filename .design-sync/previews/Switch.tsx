import { useState } from "react";
import { Switch } from "daftar-admin-console";

function Row({ label, initial, disabled }: { label: string; initial: boolean; disabled?: boolean }) {
  const [on, setOn] = useState(initial);
  return (
    <div className="row" style={{ gap: 12, justifyContent: "space-between", maxWidth: 360 }}>
      <span>{label}</span>
      <Switch on={on} onChange={setOn} label={label} disabled={disabled} />
    </div>
  );
}

export const Settings = () => (
  <div className="stack" style={{ gap: 12 }}>
    <Row label="إشعارات الطلبات الجديدة" initial />
    <Row label="إيقاف البيع مؤقتاً" initial={false} />
    <Row label="الوضع التجريبي (مقفل)" initial={false} disabled />
  </div>
);
