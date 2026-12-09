import { useQuery } from "@tanstack/react-query";
import { api } from "./api";
import { personaLabel, type PersonaKey, type Ratio, type Share } from "./personas";
import { segmentLabel } from "./segments";

// «دفتر كروت» engagement (relay customer_engagement.go, customer_nudges.go,
// customer_queues.go): who an audience reaches under the weekly cap on
// marketing pushes, the automatic nudges, and the follow-up queues.

/** What an audience of segments and personas comes to, before sending or giving anything. */
export type AudienceCount = {
  customers: number;
  reachable: number;
  /** Reachable and still under the week's cap. */
  kept: number;
  capped: number;
  /** For an offer: given it, and left out by its spare list. */
  offered: number;
  spared: number;
  cap: number;
};

export function useAudienceCount(segments: string[], personas: string[], spare: string[] = [], enabled = true) {
  const any = segments.length + personas.length > 0;
  return useQuery({
    queryKey: ["cards", "audience", segments, personas, spare],
    queryFn: () => api.post<AudienceCount>("/v1/customers/admin/audience", { segments, personas, spare }),
    enabled: enabled && any,
    staleTime: 30_000,
  });
}

/** Personas a discount offer spares by default: they buy without one. */
export const defaultSpare: PersonaKey[] = ["routine", "brand_loyal"];

/**
 * Names a logged audience: "segments:a,b", "personas:x" or
 * "segments:a;personas:x".
 */
export function audienceLabel(audience: string): string | null {
  if (!audience.startsWith("segments:") && !audience.startsWith("personas:")) return null;
  return audience
    .split(";")
    .map((part) => {
      const [dimension, keys = ""] = part.split(":");
      const names = keys.split(",").filter(Boolean);
      return dimension === "personas"
        ? `سلوك: ${names.map(personaLabel).join(" أو ")}`
        : `شرائح: ${names.map(segmentLabel).join("، ")}`;
    })
    .join(" · ");
}

// --- the push log ----------------------------------------------------------------

export type PushClass = "transactional" | "service" | "marketing" | "manual";

export type CustomerPush = { customer_id: string; kind: string; class: PushClass; title: string; at: string };

export type CustomerPushes = { recent: CustomerPush[]; marketing_week: number; cap: number };

export const pushClassLabel: Record<PushClass, string> = {
  transactional: "عن طلب",
  service: "تذكير بطلب",
  marketing: "تسويق",
  manual: "من موظف",
};

// --- nudges ---------------------------------------------------------------------

export type NudgeMode = "off" | "shadow" | "live";
export type NudgeKey = "usual_again" | "new_on_shelf";

export type NudgeTally = { chosen: number; measured: number; bought: number };

export type NudgeRule = {
  key: NudgeKey;
  mode: NudgeMode;
  updated_by?: string;
  updated_at?: string;
  would_choose: number;
  holdout_percent: number;
  shadow: NudgeTally;
  sent: NudgeTally;
  held: NudgeTally;
};

export type NudgeRecord = {
  id: string;
  rule: NudgeKey;
  customer_id: string;
  brand?: string;
  outcome: "shadow" | "scheduled" | "held";
  created_at: string;
};

export type NudgesAnswer = { rules: NudgeRule[]; recent: NudgeRecord[]; cap: number; cooldown_days: number; window_days: number };

export function useNudges() {
  return useQuery({
    queryKey: ["cards", "nudges"],
    queryFn: () => api.get<NudgesAnswer>("/v1/customers/admin/nudges"),
    staleTime: 60_000,
  });
}

export const nudgeInfo: Record<NudgeKey, { label: string; who: string; says: string }> = {
  usual_again: {
    label: "حان موعد طلبه المعتاد",
    who: "من يشتري بانتظام أو يلتزم بعلامة واحدة، وتأخر عن موعده المعتاد.",
    says: "«حان موعد ببجي؟» ويفتح صفحة العلامة التي يشتريها أكثر.",
  },
  new_on_shelf: {
    label: "جديد على الرف",
    who: "من يحب التجربة، حين تُضاف علامة جديدة من نوع ما يشتريه ولم يشترها بعد.",
    says: "«جديد في دفتر كروت: فري فاير» ويفتح صفحة العلامة.",
  },
};

export const nudgeModeLabel: Record<NudgeMode, string> = { off: "متوقف", shadow: "مراقبة فقط", live: "يُرسل" };

export const nudgeOutcomeLabel: Record<NudgeRecord["outcome"], string> = {
  shadow: "مراقبة",
  scheduled: "أُرسل",
  held: "مُستبعد للقياس",
};

// --- follow-up queues --------------------------------------------------------------

export type QueueKey = "burned" | "resellers" | "hesitant";

export type QueueMark = { queue: QueueKey; customer_id: string; note?: string; actor?: string; handled_at: string };

export type QueueRow = {
  customer_id: string;
  phone: string;
  orders: number;
  last_order_at?: string;
  credit: string;
  push_devices: number;
  refunds: number;
  last_refund_at?: string;
  recipients_30: number;
  recipients: number;
  segment?: string;
  values?: Record<string, string>;
  last_handled?: QueueMark;
  unpaid?: Ratio;
  minutes_to_pay?: number;
  methods?: Share[];
  payment_errors?: { order_id: string; method?: string; error: string; at?: string }[];
};

export type Queue = { total: number; handled: number; customers: QueueRow[] };

export function useQueues() {
  return useQuery({
    queryKey: ["cards", "queues"],
    queryFn: () => api.get<{ queues: Record<QueueKey, Queue> }>("/v1/customers/admin/queues"),
    staleTime: 30_000,
  });
}

export const queueInfo: Record<QueueKey, { label: string; about: string; act: string; done: string }> = {
  burned: {
    label: "تضرّروا من طلب",
    about: "آخر طلب دفعوا ثمنه رُدّ إليهم ولم يصلهم كرت بعده. من خسر ثقته يغادر بصمت.",
    act: "اتصل أو اكتب له معتذراً، وأضف رصيداً صغيراً إن رأيت. ثم علّمه.",
    done: "يعود إلى القائمة إن رُدّ له طلب آخر.",
  },
  resellers: {
    label: "قد يكونون تجّاراً",
    about: "أرسلوا كروتاً إلى حسابات كثيرة هذا الشهر: محل صغير أو موزّع على الأرجح.",
    act: "انظر إن كان يستحق حساب تاجر أو أسعار جملة. ليس سبباً للحظر.",
    done: "يعود بعد 30 يوماً إن بقي كذلك.",
  },
  hesitant: {
    label: "يتردّدون في الدفع",
    about: "يبدؤون طلبات ويتركونها دون دفع. أخطاء الدفع بجانبهم تقول السبب غالباً.",
    act: "انظر في أخطاء الدفع: رصيد ناقص، أو بطاقة مرفوضة، أو طريقة لا يعرفها. لا يصلهم أي تذكير تلقائي.",
    done: "يعود بعد 30 يوماً إن بقي كذلك.",
  },
};

export const queueOrder: QueueKey[] = ["burned", "hesitant", "resellers"];
