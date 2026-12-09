import { useState } from "react";
import { Tabs, Badge } from "daftar-admin-console";
import { Wallet, Receipt, Users } from "lucide-react";

export const WithIconsAndBadges = () => {
  const [tab, setTab] = useState<"wallet" | "orders" | "staff">("orders");
  return (
    <Tabs
      value={tab}
      onChange={setTab}
      tabs={[
        { id: "wallet", label: "المحفظة", icon: <Wallet /> },
        { id: "orders", label: "الطلبات", icon: <Receipt />, badge: <Badge tone="warning">3</Badge> },
        { id: "staff", label: "الموظفون", icon: <Users /> },
      ]}
    />
  );
};
