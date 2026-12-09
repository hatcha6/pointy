import { PageHeader, Button } from "daftar-admin-console";
import { Plus, Download } from "lucide-react";

export const WithActions = () => (
  <PageHeader
    title="المتاجر"
    description="كل متجر مسجّل على الخادم، برصيده وآخر بيع."
    actions={
      <>
        <Button icon={<Download />}>تصدير</Button>
        <Button variant="primary" icon={<Plus />}>إضافة متجر</Button>
      </>
    }
  />
);

export const WithCrumbs = () => (
  <PageHeader title="متجر النور للاتصالات" description="طرابلس — منذ مارس 2025" crumbs={[{ to: "/shops", label: "المتاجر" }]} />
);
