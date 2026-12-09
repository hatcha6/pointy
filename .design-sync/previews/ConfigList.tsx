import { ConfigList, Badge } from "daftar-admin-console";

export const GatewayConfig = () => (
  <div style={{ maxWidth: 560 }}>
    <ConfigList
      data={{
        test_mode: false,
        api_key_set: true,
        dafa_base_url: "https://api.dafa.ly",
        min: "5",
        quick_amounts: [10, 20, 50, 100],
        methods: ["sadad", "tadawul", "mobicash"],
        rate_limit: 30,
      }}
      hide={["plans"]}
      fields={{
        test_mode: { label: "الوضع", render: (v) => (v ? <Badge tone="warning">تجريبي</Badge> : <Badge tone="success">حقيقي</Badge>) },
        api_key_set: { label: "المفتاح مضبوط" },
        dafa_base_url: { label: "عنوان دفع" },
        min: { label: "أقل شحنة" },
        quick_amounts: { label: "مبالغ سريعة" },
        methods: { label: "طرق الدفع" },
      }}
    />
  </div>
);
