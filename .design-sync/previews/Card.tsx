import { Card, Button, Badge, Money } from "daftar-admin-console";
import { RefreshCw } from "lucide-react";

export const WithHeader = () => (
  <div style={{ maxWidth: 520 }}>
    <Card title="رصيد الموردين" hint="آخر تحديث قبل دقيقتين" actions={<Button size="sm" variant="ghost" icon={<RefreshCw />} aria-label="تحديث" />}>
      <dl className="facts">
        <div className="fact"><dt>BN Plus</dt><dd><Money value="18250.000" /></dd></div>
        <div className="fact"><dt>FazerCards</dt><dd><Money value="1240.50" currency="USD" /></dd></div>
        <div className="fact"><dt>Reloadly</dt><dd><Badge tone="warning">منخفض</Badge></dd></div>
      </dl>
    </Card>
  </div>
);

export const BodyOnly = () => (
  <div style={{ maxWidth: 520 }}>
    <Card>
      <p className="muted">لا يحتاج هذا القسم عنواناً: بطاقة بلا رأس تعرض محتواها مباشرة.</p>
    </Card>
  </div>
);
