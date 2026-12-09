import { Empty, Button } from "daftar-admin-console";
import { Receipt, Plus } from "lucide-react";

export const Default = () => <Empty title="لا نتائج" />;

export const WithAction = () => (
  <Empty icon={<Receipt />} title="لا حركات بعد">
    <p className="muted">تظهر هنا كل شحنة وسحب على محفظة هذا المتجر.</p>
    <Button size="sm" variant="primary" icon={<Plus />}>أضف حركة</Button>
  </Empty>
);
