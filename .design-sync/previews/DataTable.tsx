import { DataTable, Stacked, Badge, Money, Button, Empty } from "daftar-admin-console";
import { Store } from "lucide-react";

type Shop = { id: string; name: string; city: string; balance: string; status: "active" | "paused"; lastSale: string };

const shops: Shop[] = [
  { id: "s-104", name: "متجر النور للاتصالات", city: "طرابلس", balance: "1250.500", status: "active", lastSale: "قبل 3 دقائق" },
  { id: "s-117", name: "مكتبة الفجر", city: "بنغازي", balance: "87.000", status: "active", lastSale: "قبل ساعة" },
  { id: "s-121", name: "سوبرماركت الهدى", city: "مصراتة", balance: "0.000", status: "paused", lastSale: "قبل 4 أيام" },
  { id: "s-130", name: "اتصالات الريم", city: "الزاوية", balance: "432.750", status: "active", lastSale: "قبل 20 دقيقة" },
];

const columns = [
  { key: "name", header: "المتجر", mobile: "title" as const, cell: (s: Shop) => <Stacked title={s.name} sub={s.city} /> },
  {
    key: "status",
    header: "الحالة",
    mobile: "trailing" as const,
    cell: (s: Shop) => (s.status === "active" ? <Badge tone="success" dot>نشط</Badge> : <Badge tone="warning" dot>موقوف</Badge>),
  },
  { key: "last", header: "آخر بيع", cell: (s: Shop) => <span className="muted">{s.lastSale}</span> },
  { key: "balance", header: "الرصيد", align: "end" as const, cell: (s: Shop) => <Money value={s.balance} /> },
  { key: "actions", header: "", mobile: "actions" as const, cell: () => <Button size="sm">التفاصيل</Button> },
];

export const Shops = () => <DataTable rows={shops} columns={columns} rowKey={(s) => s.id} />;

export const Loading = () => <DataTable rows={[]} columns={columns} rowKey={(s) => s.id} loading skeletonRows={3} />;

export const EmptyState = () => (
  <DataTable rows={[]} columns={columns} rowKey={(s) => s.id} empty={<Empty icon={<Store />} title="لا متاجر تطابق البحث">جرّب اسماً آخر أو أزل عامل التصفية.</Empty>} />
);
