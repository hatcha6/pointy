import { Notice } from "daftar-admin-console";
import { Info, TriangleAlert, OctagonAlert, Coins } from "lucide-react";

export const InfoTone = () => (
  <Notice icon={<Info />}>تُحدَّث الأرصدة كل دقيقة. قد يتأخر ظهور شحنة جديدة قليلاً.</Notice>
);

export const Warning = () => (
  <Notice tone="warning" icon={<TriangleAlert />}>
    <strong>رصيد المورّد منخفض.</strong> بقي 120 دولاراً لدى FazerCards — اشحن الرصيد قبل نفاد البطاقات.
  </Notice>
);

export const Danger = () => (
  <Notice tone="danger" icon={<OctagonAlert />}>
    فشل الدفع لدى بوابة دفع. لم يُخصم شيء من الزبون، والطلب ما زال بانتظار الدفع.
  </Notice>
);

export const MoneyTone = () => (
  <Notice tone="money" icon={<Coins />}>
    يُضاف 1.5 د.ل عمولة على كل شحنة عبر البطاقة المصرفية.
  </Notice>
);
